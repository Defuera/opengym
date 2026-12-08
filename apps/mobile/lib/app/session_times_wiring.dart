import 'dart:async';

import '../data/tracker_writer.dart';
import '../models.dart';
import '../stores/coach_store.dart';
import '../store.dart';

/// Wires the two ways a finished session gets new start and end times to the
/// health writer (ADR-053):
///
/// - The coach chat: the person approved a session times draft. The server has
///   written the times in the approval, so the phone only takes them into its
///   own copy at once (no outbox write, so nothing is sent twice), then asks the
///   writer to write the session again.
/// - The session Edit screen: [AppStore.updateSession] reports a changed start
///   or end, and the writer writes the session again.
///
/// The writer does nothing while its switch is off, and nothing when the times
/// equal those of the last write.
void wireSessionTimes({required AppStore store, required CoachStore coach, required TrackerWriter writer}) {
  coach.onSessionTimesApplied = (SessionTimesDraft d) {
    store.applySessionTimes(d.sessionId, d.startedAt, d.endedAt);
    final Session? s = store.sessionById(d.sessionId);
    if (s != null) {
      unawaited(writer.onSessionTimesChanged(s));
    }
  };
  store.onSessionTimesChanged = (String id) {
    final Session? s = store.sessionById(id);
    if (s != null) {
      unawaited(writer.onSessionTimesChanged(s));
    }
  };
}
