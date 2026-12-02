import 'entry_text.dart';
import 'models.dart';

/// "3 times · last 2 Dec 2026", "1 time · last 2 Dec 2026" or "Not done yet".
String exerciseStats(MyExercise e) {
  if (e.timesLogged <= 0) {
    return 'Not done yet';
  }
  final String times = e.timesLogged == 1 ? '1 time' : '${e.timesLogged} times';
  final DateTime? d = e.lastDone == null ? null : DateTime.tryParse(e.lastDone!);
  return d == null ? times : '$times · last ${dateText(d.millisecondsSinceEpoch)}';
}

/// Whether [e] matches the search [q] (the person's name or the library name, any case).
bool exerciseMatches(MyExercise e, String q) {
  final String needle = q.trim().toLowerCase();
  return needle.isEmpty ||
      e.myName.toLowerCase().contains(needle) ||
      (e.exercise?.name ?? '').toLowerCase().contains(needle);
}
