import 'json_util.dart';

/// One field of an exercise draft that changes: [from] is the old value (null
/// when there was none), [to] the new one.
class ExerciseDraftChange {
  const ExerciseDraftChange({required this.label, this.from, required this.to});

  final String label;
  final String? from;
  final String to;

  /// The row value of the draft card: "old → new", or just the new value.
  String get line => from == null || from!.isEmpty ? to : '$from → $to';
}

/// What the coach drafted for the person's own exercise (ADR-051). Nothing
/// changes until the person approves it. [state] is open | applied | stale.
class ExerciseDraft {
  const ExerciseDraft({required this.title, this.changes = const <ExerciseDraftChange>[], this.state = 'open'});

  final String title;
  final List<ExerciseDraftChange> changes;
  final String state;

  bool get open => state == 'open';
  bool get applied => state == 'applied';

  /// The card rows: (label, "old → new").
  List<(String, String)> get rows => <(String, String)>[for (final ExerciseDraftChange c in changes) (c.label, c.line)];

  /// Reads `proposal` when its `type` is `exercise`; null for anything else.
  static ExerciseDraft? fromJson(Object? v) {
    if (v is! Map || v['type'] != 'exercise') {
      return null;
    }
    return ExerciseDraft(
      title: str(v['title']),
      changes: <ExerciseDraftChange>[
        for (final Object? c in asList(v['changes']))
          if (c is Map) ExerciseDraftChange(label: str(c['label']), from: strOrNull(c['from']), to: str(c['to'])),
      ],
      state: const <String>['open', 'applied', 'stale'].contains(v['state']) ? v['state'] as String : 'open',
    );
  }
}
