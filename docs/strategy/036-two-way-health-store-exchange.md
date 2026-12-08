# ADR-036: Two-Way Exchange With the Phone's Health Store

## Status

Accepted. Supersedes three lines of [ADR-019](019-trackers-through-the-phone-health-store.md): "Read only", "Nothing goes to the server yet" and "It never asks to write".

## Date

2026-11-25

## Context

The owner asked how hard it would be to connect the Google Health app. Offered two directions (data in, or data in and out), he answered, in his words: "I want two way information exchange".

The route stays the one in ADR-019: the phone's health store (Health Connect on Android, Apple Health on iPhone), through the `health` plugin that is already in the app. It is not a cloud interface of a brand.

## Decision

**In: health store to Gym Days to coach.**

- Two new tables, `trackerDays` (one row per local date: sleep minutes and stage minutes when present, resting heart rate, steps, active energy) and `trackerWorkouts` (one row per store workout, keyed by the store's own id: type, start, end, minutes, distance, energy, average heart rate, source app name).
- One token-checked mutation, `commands/tracker:sync`, upserts a batch. It is idempotent by date and by workout id. It caps a call at 31 days and 100 workouts and checks every field range.
- These rows are tracker readings. They are never sessions, and no AI job writes them (ADR-002).
- The app sends the last 14 days when it comes to the foreground (at most once in 15 minutes) and when the person presses "Send now". It does this only when the switch "Send tracker data to my coach" is on. The switch starts off and its turning on runs the read permission request. Sync never blocks the screen, never shows an error for being offline, and keeps no queue: the next sync sends the window again.
- Own writes do not come back (below).

**What goes to the AI provider.** ADR-019 records that the owner agreed sleep and heart rate go with coach requests. This change sends more than that, so it is listed here: for the last 7 days one line per day (sleep hours, resting heart rate, steps, active kcal); for the last 14 days one line per tracker workout (date, time, type, minutes, distance, average heart rate). It goes to `coach_turn`, `build_session`, `plan_session` and `review_session`. Missing values are left out. Each of those four prompts has one sentence: this is tracker data from the phone, use it for recovery and load, a tracker workout is not a logged session, do not comment on it unless it matters. No wording rules (ADR-022). Not stated by the owner: that stage minutes and active energy also go. They are in the tables; only the lines above reach the prompt, and the stage minutes appear in the day line when present. Review this.

**Duplicate rule.** A tracker workout that overlaps a logged session in time (give or take 15 minutes) is the same workout. It is not listed as a workout. If it has an average heart rate or energy, those two numbers appear on a line "tracker saw ..." naming that session. Otherwise it is dropped.

**Out: Gym Days to health store.**

- When a session is finished in the app, one workout is written, only when the switch "Write my sessions to Health" is on (starts off; turning it on runs the write permission request).
- Activity type from the activity name (run, walk, cycling, swimming, hiking, rowing, yoga); a session with sets is strength training; anything else is "other". Title is activity and focus. Start, end and distance (when the session has one) are written.
- Once per session id, remembered on the phone. A continued session that is finished again is not written again. Editing or deleting a session later does not touch the store; the screen says so in one line.
- A failed write never blocks finishing the session. A session logged as one text has no real times and is not written.

**Own-writes filter.** The plugin has no metadata parameter on `writeWorkoutData`, so a marker cannot be set. Workouts are told apart by the source id the plugin returns for each point: the Android package name or the iOS bundle id, `io.devartel.opengym`. A workout with that id (or that id as a prefix) is dropped when reading, in the reading code and again before sending.

## What the plugin cannot write

Read in the plugin source, `health` 13.3.1 (`lib/src/health_plugin.dart`, `writeWorkoutData`): activity type, start, end, total energy (whole kcal), total distance (whole metres), a title (used by Health Connect only) and a recording method. It cannot write sets, reps, weights, exercises, notes, heart rate or a metadata marker. So the health store gets a workout with a time and a distance, not the gym log. The app writes no energy: a session has none.

Per platform (read in `HealthDataWriter.kt` and `HealthDataWriter.swift`): Android inserts an exercise session record, plus a distance record when a distance is given. iPhone saves one `HKWorkout`. The Android activity type map has no plain swimming, so the app writes pool swimming there.

## Not verified

- NOT VERIFIED: whether the Google Health app shows workouts that another app wrote to Health Connect.
- NOT VERIFIED: any behaviour on a real phone: the permission screens, the real source ids of Fitbit data, sleep stage data, whether a written workout appears in the store and in the Google Health app, and the filter on a real device. Tests use fakes behind the `TrackerSource` interface.
- Inferred, not verified: the iOS write passes energy and distance as whole numbers and Swift reads them as doubles; the app writes no energy and the distance is whole metres, so this should hold.
- Inferred: when two sources write active energy for one day, taking the larger source avoids counting twice. The plugin has no merge for it.
- Inferred: the server reads a tracker date as given by the phone and compares it with the server time zone (`APP_TIMEZONE`). A phone in another time zone may be off by a day at the edges.

## Consequences

- Health data is now stored on the server and goes to the AI provider. It is the owner's data and he asked for it; a second user would need a consent step first.
- Reading works only while the app is in the foreground (no background sync, as in ADR-019).
- iPhone does not say whether reading was refused. An empty result looks the same as no data.
- The HealthKit capability must be on the App ID for a signed device build. Writing needs `NSHealthUpdateUsageDescription` (added) in addition to the read text.

- Decided by the agent (Proposed): when the server holds no tracker data, the coach chat context (`assembleCoachContext`, used by `coach_turn`) carries one plain fact (`NO_TRACKER_DATA_FACT`): what the app can receive, how to turn it on (Settings > Trackers), and that live heart rate never arrives. The present path, the session builder, plan and review are unchanged.

## Addendum 2026-12-02: sets go to Health Connect as exercise segments (Android)

The owner's Google Health app told him Gym Days must push its data. He said "I am sure there must be SDK or something." This addendum changes the line "It cannot write sets, reps, weights, exercises, notes" for Android only. The `health` plugin is unchanged; the app has its own small write for one case.

**What is written now.** On Android, when a finished strength session has done sets, a Kotlin channel (`HealthSegmentChannel.kt`, in the app) inserts one `ExerciseSessionRecord` with:

- title, start and end as before; `clientRecordId` = the session id, so a retry does not make a second record;
- one `ExerciseSegment` per done set: segment type, start, end, `repetitions`, `weight` (kg; left out when 0) and `setIndex`;
- `notes`: the plain log, one line per exercise, such as `Bench press: 8 × 60 kg, 8 × 62.5 kg`. At most 400 characters, cut with an ellipsis. A segment has no name field, so the exercise name lives only here;
- a distance record when the session has a distance (as the plugin did).

Everything else is as before: once per session id, the own-writes filter (the package id `io.devartel.opengym` is still the source, so the filter in the reading code is unchanged), the switch "Write my sessions to Health", and a failure never blocks finishing a session. iPhone is unchanged. Other activity kinds (run, walk and so on) are unchanged: they get no segments, because other session types allow other segment types. If the channel throws or Health Connect refuses, the plugin writes the plain workout instead.

**Alpha dependency.** `weight`, `setIndex` and `isSegmentTypeCompatibleWithSessionType` exist only from `androidx.health.connect:connect-client:1.2.0-alpha06`. The app declares it in `android/app/build.gradle.kts`. The `health` plugin 13.3.1 pins `1.2.0-alpha02`; Gradle takes the higher version (checked with `gradlew :app:dependencies`: `alpha02 -> alpha06`) and the debug build compiles. Using an alpha was accepted by the owner's side. The API may change before a stable release.

**Rules the library enforces** (read in the `1.2.0-alpha06` sources, `ExerciseSessionRecord.kt` `init`, and `ExerciseSegment.kt`): `startTime` before `endTime`; segments do not overlap (touching is allowed); every segment lies inside the session's time; a segment type must be allowed for the session type. A strength training session allows all the weight-training types and the universal ones (`OTHER_WORKOUT`, `REST`, `PAUSE`, `STRETCHING`, `UNKNOWN`). The app's code obeys these. On Android 14 with extension 21 the library defers the check to the platform, whose rules are not read here (inferred: the same).

**Name to type map.** A plain keyword map in `lib/data/tracker_segments.dart` (`segmentTypeFor`), first match wins, on the lower-cased words of the name: leg press; leg curl or hamstring curl; leg extension; leg raise or knee raise; hip thrust or glute bridge; lateral raise or side raise; front raise; barbell overhead, barbell shoulder or military press (barbell shoulder press); shoulder press, overhead press, OHP or Arnold (shoulder press); bench, chest press or incline press (bench press); deadlift or RDL; squat; lunge or split squat; pull-up or chin-up; lat pull or pulldown; plank; curl (arm curl); row or rows as a whole word (dumbbell row); back extension or hyperextension; sit-up; crunch; kettlebell swing; burpee; clean or snatch (weightlifting). No match: `WEIGHTLIFTING` for a set exercise, `OTHER_WORKOUT` for a time exercise. The map is a best guess at what each name means; it is not checked against real exercise names the owner uses.

**Time exercises** (minutes, distance) in a strength session: written as a segment with no reps and no weight, using the same map (so "Plank" is `PLANK`), else `OTHER_WORKOUT`. Their minutes and distance are in the notes line.

**Segment times: an approximation.** The app records one time per set, when it was marked done (`SetEntry.at`), not when it began. When every done set has that time, a segment ends at it and starts 45 seconds before it, but not before the previous segment ends; times are clamped into the session. A set that would get no time is left out of the segments and stays in the notes. When any done set has no time (older data), all done sets are spread evenly in order over start..end. These times are not what the person did. Only done sets are written, never planned ones. `setIndex` counts from 0 among the done sets of one exercise (inferred: the library does not say whether it starts at 0 or 1).

**Permissions.** No new permission. `WRITE_EXERCISE` and `WRITE_DISTANCE` are already in the manifest and requested by the switch. Segments are part of the exercise session record (inferred from the library: `HealthPermission.kt` has only `WRITE_EXERCISE` and a separate `WRITE_EXERCISE_ROUTE`; there is no segment permission).

**Bet.**

- Metric: the owner sees the sets of a finished session (exercise, reps, weight) in Health Connect or the Google Health app.
- Before: no. Only a workout with times and a title.
- Expected: yes in Health Connect.
- Read date: 2026-12-15, by asking the owner. Verdict to be written then.

**Not verified.**

- NOT VERIFIED: nothing ran on a real phone. The code compiled (debug APK) and the Dart parts are unit tested; the Kotlin write was never run, so a runtime rejection by Health Connect is possible.
- NOT VERIFIED: whether the Google Health app or its coach shows or reads segments, weight or notes. Health Connect may hold them and the app may still show only the workout.
- NOT VERIFIED: whether Health Connect shows the notes and the segments in its own screens.
- Inferred: a retry with the same `clientRecordId` replaces the record rather than duplicating it (from the `Metadata` documentation).
- Inferred: segment types in the notes and map suit the owner's exercise names.

## Addendum 2026-12-02 (second): backfill and a "written" icon

The owner said: "Can we display a little synced icon on every synced session? And please make sure that all the sessions are synced." Reading of "synced": a session written to the health store. This is the agent's reading, not the owner's words. Sessions are already synced to the server by the outbox; that is not what is shown.

**Backfill.** Before, only a session finished while the switch was on was written. Now `TrackerWriter.backfill()` writes every finished session that is not remembered as written and that `workoutWriteFor` accepts. It runs:

- when the switch is turned on, after the write permission is given (not awaited by the switch);
- at every app start while the switch is on (`compose.dart`, after the settings load);
- when the app connects to the server (`connection.onConnected`), because sessions from the server may arrive after the start.

Sessions go oldest first, one after another, off the tap path. A failure or refusal on one session does not stop the rest; that session is not remembered, so the next run tries it again. Two calls at once share one run, and a session being written is skipped by the other path (finishing a session while a backfill runs). Turning the switch off stops a run. The once-per-session rule stands: an id that is remembered is never written again.

**Never written.** A session logged as one text (start and end are the same moment), a session without an end, with an end not after the start, or longer than 12 hours (`workoutWriteFor` returns null). Sessions the plugin wrote earlier without sets are remembered as written and are NOT rewritten: a rewrite would make a second workout (iPhone has no record id; Health Connect would replace by `clientRecordId` only on the segment path, inferred). The number of remembered ids is raised from 500 to 5000, because a forgotten id would make the backfill write that session again.

**Icon.** A small quiet cloud-with-check icon (`WrittenIcon`, tooltip and semantics label "Written to Health") on each session row of the Recent list, and in the recap header, when the session id is remembered as written. The writer is a `ChangeNotifier` that forwards changes of the tracker settings, so the icon appears when a write finishes. The Trackers screen shows one muted line under the switch, such as "42 of 45 sessions written to Health Connect": written sessions over the sessions the app can write plus those already written. The server-built "recent sessions" dashboard module has no session id and shows no icon.

**Bet.**

- Metric: share of the owner's finished sessions that are written to Health.
- Before: unknown; at most the sessions finished since he turned the switch on.
- Expected: all sessions that have real times.
- Read date: 2026-12-15, from the count line on the Trackers screen (ask the owner).

**Not verified.**

- NOT VERIFIED: nothing ran on a real phone.
- NOT VERIFIED: whether Health Connect accepts, or the Google Health app shows, workouts dated far in the past.
- A tracker (watch) workout of the same time is not removed, so Health may show two workouts for one past session.

## Addendum, 2026-12-03: the plugin's write is not used on Android

Seen on the owner's Pixel (crash log, `NoSuchMethodError` in `cachet.plugins.health.HealthDataWriter$writeWorkoutData`): the `health` plugin is compiled against `connect-client:1.2.0-alpha02`, and the app ships `1.2.0-alpha06` for the sets. The session record constructor the plugin calls does not exist in the newer library, so every plugin write stopped the app. Reading through the plugin works (seen on the same phone).

- On Android the app's own channel now writes every workout, of every kind; only a strength session carries segments. The plugin's write is never called there.
- A failed channel write is reported as not written. The backfill tries again at the next start. There is no fallback to the plugin.
- The channel catches errors of every kind, so a write can never stop the app.
- Verified on the Pixel on 2026-12-03: after this change Health Connect lists Gym Days with "Contributed Data: true" and counts its writes; the app stayed up. Not verified: what the Health Connect screens and the Google Health app show for these records.
- Same day: heart rate is read only inside the time of each store workout. Reading 14 days of all samples ran the app out of memory on the same phone.

## Addendum 2026-12-08: a changed start or end time is written again

The once-per-session rule gets one exception (ADR-053). When the start or end of a session that is already written changes, by the session Edit screen or by a time draft the person approves in the coach chat, and the writer switch is on, the app writes it again with the same `clientRecordId` and `clientRecordVersion` + 1. Health Connect keeps the record with the highest version (Verified, reference page of `Metadata` read 2026-12-08, see ADR-053). The tracker prefs keep the version and the written start and end per session id; an id written before this change counts as version 1. A change of anything else (sets, notes) writes nothing. iPhone: the plugin has no record id, so nothing is written again there. A record written by the plugin before 2026-12-03 has no client record id and is not replaced (Inferred).
