package io.devartel.opengym

import android.content.Context
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.records.DistanceRecord
import androidx.health.connect.client.records.ExerciseSegment
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.metadata.Device
import androidx.health.connect.client.records.metadata.Metadata
import androidx.health.connect.client.units.Length
import androidx.health.connect.client.units.Mass
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.ZoneId

// Writes one workout, a strength training session with exercise segments (ADR-036
// addendum). The `health` plugin cannot write segments. The record carries the
// session id as its client record id, so a retry replaces, not duplicates; a
// changed session is written again with a higher client record version.
// Needs the permission WRITE_EXERCISE (and WRITE_DISTANCE for a distance),
// which the "Write my sessions to Health" switch already asks for.
class HealthSegmentChannel(private val context: Context, messenger: BinaryMessenger) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    init {
        MethodChannel(messenger, NAME).setMethodCallHandler { call, result ->
            if (call.method != "writeSession") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            scope.launch {
                try {
                    write(call)
                    result.success(true)
                } catch (e: Throwable) {
                    // An Error too (a missing method must not stop the app). Dart reports not written.
                    result.error("write_failed", e.message, null)
                }
            }
        }
    }

    private suspend fun write(call: MethodCall) {
        val client = HealthConnectClient.getOrCreate(context)
        val clientId = call.argument<String>("clientRecordId")
        // A write with the same client record id and a HIGHER client record version
        // replaces the record in Health Connect (ADR-053); the same version is ignored.
        val version = (call.argument<Number>("clientRecordVersion") ?: 1).toLong()
        val metadata = if (clientId != null) {
            Metadata.manualEntry(clientRecordId = clientId, clientRecordVersion = version, device = Device(Device.TYPE_PHONE))
        } else {
            Metadata.manualEntry(device = Device(Device.TYPE_PHONE))
        }
        val start = Instant.ofEpochMilli(call.argument<Number>("startMs")!!.toLong())
        val end = Instant.ofEpochMilli(call.argument<Number>("endMs")!!.toLong())
        val zone = ZoneId.systemDefault().rules
        val segments = (call.argument<List<Map<String, Any?>>>("segments") ?: emptyList()).map { m ->
            ExerciseSegment(
                startTime = Instant.ofEpochMilli((m["startMs"] as Number).toLong()),
                endTime = Instant.ofEpochMilli((m["endMs"] as Number).toLong()),
                segmentType = segmentType(m["type"] as String),
                repetitions = (m["reps"] as Number).toInt(),
                weight = (m["kg"] as Number?)?.let { Mass.kilograms(it.toDouble()) },
                setIndex = (m["setIndex"] as Number?)?.toInt(),
            )
        }
        val records = mutableListOf<androidx.health.connect.client.records.Record>(
            ExerciseSessionRecord(
                startTime = start,
                startZoneOffset = zone.getOffset(start),
                endTime = end,
                endZoneOffset = zone.getOffset(end),
                metadata = metadata,
                exerciseType = exerciseType(call.argument<String>("kind")),
                title = call.argument<String>("title"),
                notes = call.argument<String>("notes"),
                segments = segments,
            ),
        )
        val metres = call.argument<Number>("distanceM")?.toDouble()
        if (metres != null && metres > 0) {
            records.add(
                DistanceRecord(
                    startTime = start,
                    startZoneOffset = zone.getOffset(start),
                    endTime = end,
                    endZoneOffset = zone.getOffset(end),
                    distance = Length.meters(metres),
                    metadata = if (clientId != null) {
                        Metadata.manualEntry(clientRecordId = "$clientId-distance", clientRecordVersion = version, device = Device(Device.TYPE_PHONE))
                    } else {
                        metadata
                    },
                ),
            )
        }
        client.insertRecords(records)
    }

    // The Dart enum WorkoutKind names.
    private fun exerciseType(kind: String?): Int = when (kind) {
        "strength" -> ExerciseSessionRecord.EXERCISE_TYPE_STRENGTH_TRAINING
        "running" -> ExerciseSessionRecord.EXERCISE_TYPE_RUNNING
        "walking" -> ExerciseSessionRecord.EXERCISE_TYPE_WALKING
        "cycling" -> ExerciseSessionRecord.EXERCISE_TYPE_BIKING
        "swimming" -> ExerciseSessionRecord.EXERCISE_TYPE_SWIMMING_POOL
        "hiking" -> ExerciseSessionRecord.EXERCISE_TYPE_HIKING
        "rowing" -> ExerciseSessionRecord.EXERCISE_TYPE_ROWING
        "yoga" -> ExerciseSessionRecord.EXERCISE_TYPE_YOGA
        else -> ExerciseSessionRecord.EXERCISE_TYPE_OTHER_WORKOUT
    }

    // The Dart enum SegmentType names, one to one. Unknown names fall back to
    // WEIGHTLIFTING, which a strength session accepts.
    private fun segmentType(name: String): Int = when (name) {
        "benchPress" -> ExerciseSegment.EXERCISE_SEGMENT_TYPE_BENCH_PRESS
        "squat" -> ExerciseSegment.EXERCISE_SEGMENT_TYPE_SQUAT
        "deadlift" -> ExerciseSegment.EXERCISE_SEGMENT_TYPE_DEADLIFT
        "latPullDown" -> ExerciseSegment.EXERCISE_SEGMENT_TYPE_LAT_PULL_DOWN
        "legPress" -> ExerciseSegment.EXERCISE_SEGMENT_TYPE_LEG_PRESS
        "legCurl" -> ExerciseSegment.EXERCISE_SEGMENT_TYPE_LEG_CURL
        "legExtension" -> ExerciseSegment.EXERCISE_SEGMENT_TYPE_LEG_EXTENSION
        "lunge" -> ExerciseSegment.EXERCISE_SEGMENT_TYPE_LUNGE
        "pullUp" -> ExerciseSegment.EXERCISE_SEGMENT_TYPE_PULL_UP
        "plank" -> ExerciseSegment.EXERCISE_SEGMENT_TYPE_PLANK
        "hipThrust" -> ExerciseSegment.EXERCISE_SEGMENT_TYPE_HIP_THRUST
        "shoulderPress" -> ExerciseSegment.EXERCISE_SEGMENT_TYPE_SHOULDER_PRESS
        "barbellShoulderPress" -> ExerciseSegment.EXERCISE_SEGMENT_TYPE_BARBELL_SHOULDER_PRESS
        "armCurl" -> ExerciseSegment.EXERCISE_SEGMENT_TYPE_ARM_CURL
        "dumbbellRow" -> ExerciseSegment.EXERCISE_SEGMENT_TYPE_DUMBBELL_ROW
        "lateralRaise" -> ExerciseSegment.EXERCISE_SEGMENT_TYPE_LATERAL_RAISE
        "frontRaise" -> ExerciseSegment.EXERCISE_SEGMENT_TYPE_FRONT_RAISE
        "crunch" -> ExerciseSegment.EXERCISE_SEGMENT_TYPE_CRUNCH
        "sitUp" -> ExerciseSegment.EXERCISE_SEGMENT_TYPE_SIT_UP
        "backExtension" -> ExerciseSegment.EXERCISE_SEGMENT_TYPE_BACK_EXTENSION
        "legRaise" -> ExerciseSegment.EXERCISE_SEGMENT_TYPE_LEG_RAISE
        "kettlebellSwing" -> ExerciseSegment.EXERCISE_SEGMENT_TYPE_KETTLEBELL_SWING
        "burpee" -> ExerciseSegment.EXERCISE_SEGMENT_TYPE_BURPEE
        "otherWorkout" -> ExerciseSegment.EXERCISE_SEGMENT_TYPE_OTHER_WORKOUT
        else -> ExerciseSegment.EXERCISE_SEGMENT_TYPE_WEIGHTLIFTING
    }

    companion object {
        const val NAME = "io.devartel.opengym/health_segments"
    }
}
