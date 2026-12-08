import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models.dart';
import 'tracker_prefs.dart';
import 'tracker_source.dart';
import 'tracker_write_mapping.dart';

/// What a write attempt did.
enum WriteOutcome { written, rewritten, off, alreadyWritten, nothingToWrite, cannotReplace, refused, failed }

/// Writes a finished session to the phone's health store, once per session id,
/// when the person turned "Write my sessions to Health" on (ADR-036). A
/// failure never reaches the caller and never holds up finishing a session.
/// Deleting a session later does not touch the store. A change of the start or
/// end time of a written session writes it again with a higher record version,
/// so Health Connect replaces the record, not adds a second one (ADR-053).
///
/// With the switch on, [backfill] also writes the finished sessions that were
/// never written. The writer tells its listeners when the set of written ids
/// or the switch changes, so a row can show its icon without a restart.
class TrackerWriter extends ChangeNotifier {
  TrackerWriter({required this.source, required this.settings, List<Session> Function()? sessions})
      : _sessions = sessions ?? (() => const <Session>[]) {
    settings.addListener(notifyListeners);
  }

  final TrackerSource source;
  final TrackerSettings settings;
  final List<Session> Function() _sessions;

  Future<void>? _running;
  final Set<String> _inFlight = <String>{};

  bool get on => settings.state.writeOn;

  /// Whether the session with [id] is remembered as written to the store.
  bool isWritten(String id) => settings.state.writtenIds.contains(id);

  /// The written ids, for a row that shows an icon.
  Set<String> get writtenIds => settings.state.writtenIds;

  /// (written, total) over the sessions this app can write: those the mapping
  /// accepts, plus any that are already written.
  ({int written, int total}) get counts {
    int written = 0;
    int total = 0;
    for (final Session s in _sessions()) {
      final bool done = isWritten(s.id);
      if (done || workoutWriteFor(s) != null) {
        total++;
        if (done) {
          written++;
        }
      }
    }
    return (written: written, total: total);
  }

  /// Turns writing on or off. On: asks for write permission first; stays off
  /// when the store is missing or the request failed; then starts [backfill]
  /// without waiting for it. Returns the new state.
  Future<bool> setOn(bool value) async {
    if (value) {
      try {
        if (!await source.available() || !await source.connectWrite()) {
          return false;
        }
      } catch (_) {
        return false;
      }
    }
    await settings.update((TrackerPrefsState s) => s.copyWith(writeOn: value));
    if (value) {
      unawaited(backfill());
    }
    return value;
  }

  /// Writes every finished session that is not yet written, oldest first, one
  /// after another. Does nothing when the switch is off. A session the mapping
  /// rejects is skipped; a failure on one does not stop the rest, and that one
  /// is tried again at the next run. A second call while one runs joins it.
  /// Never throws.
  Future<void> backfill() => _running ??= _backfill().whenComplete(() => _running = null);

  Future<void> _backfill() async {
    try {
      final List<Session> todo = <Session>[..._sessions()]
        ..sort((Session a, Session b) => a.startedAt.compareTo(b.startedAt));
      for (final Session s in todo) {
        if (!on) {
          return;
        }
        await onSessionFinished(s);
        // A written session whose times differ from the last write (a rewrite that failed, or a change from another device).
        final WrittenWorkout? last = settings.state.writtenWorkouts[s.id];
        if (last != null && _timesDiffer(last, s)) {
          await onSessionTimesChanged(s);
        }
      }
    } catch (_) {
      // A broken run is tried again at the next start.
    }
  }

  /// Writes [session] once. Never throws.
  Future<WriteOutcome> onSessionFinished(Session session) async {
    try {
      if (!on) {
        return WriteOutcome.off;
      }
      if (isWritten(session.id) || _inFlight.contains(session.id)) {
        return WriteOutcome.alreadyWritten;
      }
      final WorkoutWrite? w = workoutWriteFor(session);
      if (w == null) {
        return WriteOutcome.nothingToWrite;
      }
      _inFlight.add(session.id);
      try {
        if (!await source.writeWorkout(w)) {
          return WriteOutcome.refused;
        }
        await _remember(session, 1);
      } finally {
        _inFlight.remove(session.id);
      }
      return WriteOutcome.written;
    } catch (_) {
      return WriteOutcome.failed;
    }
  }

  static bool _timesDiffer(WrittenWorkout w, Session s) => s.endedAt != null && (w.startMs != s.startedAt || w.endMs != s.endedAt);

  Future<void> _remember(Session s, int version) => settings.update((TrackerPrefsState x) => x.copyWith(
        writtenIds: <String>{...x.writtenIds, s.id},
        writtenWorkouts: <String, WrittenWorkout>{
          ...x.writtenWorkouts,
          if (s.endedAt != null) s.id: WrittenWorkout(version: version, startMs: s.startedAt, endMs: s.endedAt!),
        },
      ));

  /// The start or end of [session] changed (the session Edit screen, or the
  /// coach's approved times, ADR-053). A session never written is written now,
  /// as for a finished one. A written session whose times equal the last write
  /// is left alone. Otherwise it is written again with the next version, and
  /// Health Connect replaces the old record. Where the store cannot replace
  /// (iPhone) nothing is written. Needs the writer switch on. Never throws.
  Future<WriteOutcome> onSessionTimesChanged(Session session) async {
    try {
      if (!on) {
        return WriteOutcome.off;
      }
      if (!isWritten(session.id)) {
        return onSessionFinished(session);
      }
      if (_inFlight.contains(session.id)) {
        return WriteOutcome.alreadyWritten;
      }
      final WrittenWorkout? last = settings.state.writtenWorkouts[session.id];
      if (last != null && !_timesDiffer(last, session)) {
        return WriteOutcome.alreadyWritten;
      }
      if (!source.canReplaceWorkout) {
        return WriteOutcome.cannotReplace;
      }
      final int version = (last?.version ?? 1) + 1;
      final WorkoutWrite? w = workoutWriteFor(session, version: version);
      if (w == null) {
        return WriteOutcome.nothingToWrite;
      }
      _inFlight.add(session.id);
      try {
        if (!await source.writeWorkout(w)) {
          return WriteOutcome.refused;
        }
        await _remember(session, version);
      } finally {
        _inFlight.remove(session.id);
      }
      return WriteOutcome.rewritten;
    } catch (_) {
      return WriteOutcome.failed;
    }
  }

  @override
  void dispose() {
    settings.removeListener(notifyListeners);
    super.dispose();
  }
}
