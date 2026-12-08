import 'dart:async';

import '../data/convex_client.dart';
import '../models.dart';
import '../store.dart';
import 'exercise_art_store.dart';

/// An approved exercise draft that changes the name reaches the open session
/// and the whole log (ADR-051 addendum, 2026-12-08). Every exercise that goes
/// by one of the exercise's old names takes the new name, through [AppStore]
/// (the open session is saved on the phone, then sent with `rev`; the server
/// renamed its own copies in the approval, so the log queues no writes).
class ExerciseRename {
  ExerciseRename({required this.client, required this.store, this.art});

  final ConvexClient client;
  final AppStore store;
  final ExerciseArtStore? art;

  /// How long to wait for the server to say which exercise a name belongs to.
  static const Duration lookupWait = Duration(seconds: 4);

  /// Handles one applied draft. Never throws. A draft with no name change does nothing.
  Future<void> onApplied(ExerciseDraft draft) async {
    ExerciseDraftChange? change;
    for (final ExerciseDraftChange c in draft.changes) {
      if (c.label == 'Name') {
        change = c;
      }
    }
    final String from = (change?.from ?? '').trim();
    final String to = (change?.to ?? '').trim();
    if (change == null || from.isEmpty || to.isEmpty) {
      return;
    }
    final String toKey = exerciseArtKey(to);
    final Set<String> keys = <String>{exerciseArtKey(from)};
    // Older names of the exercise (kept as name keys on the server) also count:
    // a name of the open session counts when the server resolves it to the
    // exercise that now has the new name.
    // (Names of the open session only: older sessions come from the server, which
    // renames by every old name of the exercise.)
    for (final String n in <String>{for (final Exercise e in store.active?.exercises ?? <Exercise>[]) e.name}) {
      final String k = exerciseArtKey(n);
      if (k == toKey || keys.contains(k)) {
        continue;
      }
      try {
        final MyExercise? mine = await client.watchMyExercise(name: n).first.timeout(lookupWait);
        if (mine != null && exerciseArtKey(mine.myName) == toKey) {
          keys.add(k);
        }
      } catch (_) {
        // Offline or no answer: this name is left as it is.
      }
    }
    for (final (String, String) p in store.renameExercises(keys, to)) {
      art?.inherit(p.$1, p.$2);
    }
  }
}
