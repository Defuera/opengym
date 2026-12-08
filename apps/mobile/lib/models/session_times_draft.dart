import 'exercise_draft.dart';
import 'json_util.dart';

/// What the coach drafted for the start and end of a finished session
/// (ADR-053). Nothing changes until the person approves it. [startedAt] and
/// [endedAt] are the new times, in ms. [state] is open | applied | stale.
class SessionTimesDraft {
  const SessionTimesDraft({
    required this.sessionId,
    required this.title,
    required this.startedAt,
    required this.endedAt,
    this.changes = const <ExerciseDraftChange>[],
    this.state = 'open',
  });

  final String sessionId;
  final String title;
  final int startedAt;
  final int endedAt;

  /// The card rows: Start, End, Duration (old to new) and Why.
  final List<ExerciseDraftChange> changes;
  final String state;

  bool get open => state == 'open';
  bool get applied => state == 'applied';

  /// The card rows: (label, "old → new").
  List<(String, String)> get rows => <(String, String)>[for (final ExerciseDraftChange c in changes) (c.label, c.line)];

  /// Reads `proposal` when its `type` is `session_times`; null for anything else.
  static SessionTimesDraft? fromJson(Object? v) {
    if (v is! Map || v['type'] != 'session_times') {
      return null;
    }
    return SessionTimesDraft(
      sessionId: str(v['sessionId']),
      title: str(v['title']),
      startedAt: intOf(v['startedAt']),
      endedAt: intOf(v['endedAt']),
      changes: <ExerciseDraftChange>[
        for (final Object? c in asList(v['changes']))
          if (c is Map) ExerciseDraftChange(label: str(c['label']), from: strOrNull(c['from']), to: str(c['to'])),
      ],
      state: const <String>['open', 'applied', 'stale'].contains(v['state']) ? v['state'] as String : 'open',
    );
  }
}
