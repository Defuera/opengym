import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opengym/app/deps.dart';
import 'package:opengym/models.dart';
import 'package:opengym/screens/session_screen.dart';

import 'support/exercise_fixtures.dart';
import 'support/exercise_host.dart';
import 'support/fake_convex_client.dart';

ValueKey<String> _k(String s) => ValueKey<String>(s);

void main() {
  test('needs input means: no movement text, decided in one place', () {
    expect(flatAbs().needsInput, isFalse);
    expect(flatAbs(understanding: 'person').needsInput, isFalse);
    expect(flatAbs(exercise: null).needsInput, isTrue);
    expect(flatAbs(exercise: const LibraryExercise(exerciseId: 'x', name: 'X')).needsInput, isTrue);
  });

  testWidgets('the session cards and the panel title show the badge for an exercise the coach cannot describe only', (WidgetTester t) async {
    tallPhone(t);
    final FakeConvexClient fake = FakeConvexClient();
    fake.myExercises.set(<MyExercise>[
      flatAbs(),
      const MyExercise(userExerciseId: 'ux:curl', myName: 'Curl'),
    ]);
    final AppDeps d = await exerciseDeps(t, fake);
    d.store.begin(
      activity: 'Gym',
      prepared: <Exercise>[
        Exercise(id: 'a', name: 'Flat abs', fresh: false, sets: <SetEntry>[SetEntry(reps: 10, kg: 0)]),
        Exercise(id: 'b', name: 'Curl', fresh: false, sets: <SetEntry>[SetEntry(reps: 10, kg: 20)]),
      ],
    );
    await t.pumpWidget(MaterialApp(home: SessionScreen(store: d.store, deps: d)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    // Cards: only Curl has the badge. The panel shows Flat abs (no badge).
    expect(find.byKey(_k('needs-input-badge')), findsNothing); // a mark only: no tap area
    expect(find.byKey(_k('needs-input-mark')), findsOneWidget);
    d.store.pickExercise(1);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(_k('needs-input-mark')), findsNWidgets(2)); // card and panel title
    await t.pumpWidget(const SizedBox.shrink());
  });
}
