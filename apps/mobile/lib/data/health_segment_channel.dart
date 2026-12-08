import 'package:flutter/services.dart';

import 'tracker_segments.dart';
import 'tracker_source.dart';

/// Writes one workout to Health Connect, a strength session with its exercise segments,
/// through a small Kotlin channel in the app (`HealthSegmentChannel.kt`). The
/// `health` plugin cannot write segments (ADR-036 addendum, 2026-12-02).
/// Android only.
abstract class SegmentChannel {
  /// True when Health Connect took the record. Throws on a platform error.
  Future<bool> writeSession(WorkoutWrite w);
}

class MethodSegmentChannel implements SegmentChannel {
  MethodSegmentChannel({MethodChannel? channel}) : _channel = channel ?? const MethodChannel(name);

  static const String name = 'io.devartel.opengym/health_segments';
  final MethodChannel _channel;

  @override
  Future<bool> writeSession(WorkoutWrite w) async {
    final double? km = w.distanceKm;
    final bool? ok = await _channel.invokeMethod<bool>('writeSession', <String, Object?>{
      'clientRecordId': w.sessionId,
      'clientRecordVersion': w.version,
      'kind': w.kind.name,
      'title': w.title,
      'notes': w.notes,
      'startMs': w.start.millisecondsSinceEpoch,
      'endMs': w.end.millisecondsSinceEpoch,
      'distanceM': km == null || km <= 0 ? null : (km * 1000).round(),
      'segments': <Map<String, Object?>>[for (final WorkoutSegment g in w.segments) segmentJson(g)],
    });
    return ok ?? false;
  }
}

/// What the channel receives for one segment. The type is the enum name.
Map<String, Object?> segmentJson(WorkoutSegment g) => <String, Object?>{
      'type': g.type.name,
      'startMs': g.start.millisecondsSinceEpoch,
      'endMs': g.end.millisecondsSinceEpoch,
      'reps': g.reps,
      'kg': g.kg,
      'setIndex': g.setIndex,
    };
