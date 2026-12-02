import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opengym/app/deps.dart';
import 'package:opengym/models.dart';
import 'package:opengym/screens/session_screen.dart';

import 'support/exercise_host.dart';
import 'support/fake_convex_client.dart';

/// A new exercise name typed in a session is told to the server (ADR-048), and never holds up the tap.
Future<AppDeps> _typeNewExercise(WidgetTester t, FakeConvexClient fake, {bool connected = true}) async {
  tallPhone(t);
  final AppDeps d = await exerciseDeps(t, fake, connected: connected);
  d.store.begin(prepared: <Exercise>[]);
  await t.pumpWidget(MaterialApp(home: SessionScreen(store: d.store, deps: d)));
  await t.pump();
  await t.tap(find.byKey(const ValueKey<String>('add-exercise')));
  await t.pumpAndSettle();
  await t.enterText(find.byType(TextField), 'treadmill');
  await t.pump();
  await t.tap(find.text('Add "Treadmill"'));
  await t.pumpAndSettle();
  await t.tap(find.text('Time'));
  await t.pumpAndSettle();
  return d;
}

void main() {
  testWidgets('online: the new name goes to the server', (WidgetTester t) async {
    final FakeConvexClient fake = FakeConvexClient();
    final AppDeps d = await _typeNewExercise(t, fake);
    expect(d.store.currentExercise!.name, 'Treadmill');
    expect(fake.calls, contains('ensureExercise:Treadmill'));
    expect(d.exercises.pendingCount, 0);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a failing server never blocks the tap; the name waits for a retry', (WidgetTester t) async {
    final FakeConvexClient fake = FakeConvexClient()..online = false;
    final AppDeps d = await _typeNewExercise(t, fake);
    expect(d.store.currentExercise!.name, 'Treadmill');
    expect(d.exercises.pendingCount, 1);
    fake.online = true;
    d.exercises.retryPending();
    await t.runAsync(() => Future<void>.delayed(Duration.zero));
    expect(d.exercises.pendingCount, 0);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('offline: nothing is sent at first, the exercise is added all the same', (WidgetTester t) async {
    final FakeConvexClient fake = FakeConvexClient();
    final AppDeps d = await _typeNewExercise(t, fake, connected: false);
    expect(d.store.currentExercise!.name, 'Treadmill');
    expect(fake.calls.where((String c) => c.startsWith('ensureExercise')), isEmpty);
    expect(d.exercises.pendingCount, 1);
    await t.pumpWidget(const SizedBox.shrink());
  });
}
