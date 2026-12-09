import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opengym/app/deps.dart';
import 'package:opengym/models.dart';
import 'package:opengym/screens/home_screen.dart';
import 'package:opengym/screens/open_session_check.dart';
import 'package:opengym/screens/session_screen.dart';

import 'support/fake_convex_client.dart';
import 'support/sheet_fixtures.dart';
import 'support/test_deps.dart';

const StartProposal _legs = StartProposal(
  kind: 'gym',
  type: 'Gym',
  focus: 'Legs',
  plan: Plan(
    id: 'x',
    focus: 'Legs',
    createdAt: 1,
    source: 'ai',
    rationale: 'Legs are due',
    exercises: <PlanExercise>[
      PlanExercise(name: 'Leg press', sets: <PlanSet>[PlanSet(reps: 8, kg: 60)]),
      PlanExercise(name: 'Squat', sets: <PlanSet>[PlanSet(reps: 8, kg: 60)]),
    ],
  ),
);

/// An open Gym / Upper session: Bench has a done set at [lastSet], Curl none.
void _openUpper(AppDeps d, int lastSet, {bool done = true}) {
  d.store.begin(focus: 'Upper', prepared: <Exercise>[
    Exercise(id: 'b', name: 'Bench', sets: <SetEntry>[
      SetEntry(reps: 8, kg: 60, done: done, at: done ? lastSet - 60000 : null),
      SetEntry(reps: 8, kg: 60, done: done, at: done ? lastSet : null),
    ]),
    Exercise(id: 'c', name: 'Curl', sets: <SetEntry>[SetEntry(reps: 10, kg: 20)]),
  ]);
}

Future<(FakeConvexClient, AppDeps)> _start(WidgetTester t, {bool done = true, int agoMin = 90}) async {
  t.view.physicalSize = const Size(800, 2000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final (FakeConvexClient fake, AppDeps d) = await openHome(t);
  _openUpper(d, DateTime.now().millisecondsSinceEpoch - agoMin * 60000, done: done);
  await t.pump();
  await openStart(t);
  await pickType(t, 'Gym');
  await t.tap(find.text('Start'));
  await t.pump();
  return (fake, d);
}

void main() {
  testWidgets('a start request finishes nothing until the new session begins', (WidgetTester t) async {
    final (FakeConvexClient fake, AppDeps d) = await _start(t);
    expect(fake.startSent, hasLength(1));
    expect(d.store.active!.focus, 'Upper');
    expect(d.store.hasDoneSet, isTrue);
    expect(d.store.sessionById(d.store.active!.id), isNull);
    await t.pumpWidget(const SizedBox.shrink()); // the request is cancelled
    expect(d.store.active!.focus, 'Upper');
  });

  testWidgets('the new session finishes the old one at its last set, once, and opens on its first exercise', (WidgetTester t) async {
    final (FakeConvexClient fake, AppDeps d) = await _start(t);
    final int last = d.store.lastSetAt!;
    final List<String> saved = <String>[];
    d.store.onSessionSaved = saved.add;
    final String oldId = d.store.active!.id;
    fake.answerStart(StartRequest(requestId: fake.lastStartId, status: 'ready', proposal: _legs));
    await t.pumpAndSettle();
    expect(saved, <String>[oldId]);
    expect(d.store.sessionById(oldId)!.endedAt, last);
    expect(find.byType(SessionScreen), findsOneWidget);
    expect(d.store.active!.id, isNot(oldId));
    expect(d.store.active!.focus, 'Legs');
    expect(d.store.curEx, 0);
    expect(find.text('Your session from today was finished at ${clockOf(last)}.'), findsOneWidget);
  });

  testWidgets('an open session with no done set is replaced as before, no message', (WidgetTester t) async {
    final (FakeConvexClient fake, AppDeps d) = await _start(t, done: false);
    final List<String> saved = <String>[];
    d.store.onSessionSaved = saved.add;
    fake.answerStart(StartRequest(requestId: fake.lastStartId, status: 'ready', proposal: _legs));
    await t.pumpAndSettle();
    expect(d.store.active!.focus, 'Legs');
    expect(saved, isEmpty);
    expect(find.byKey(const ValueKey<String>('auto-finished-note')), findsNothing);
  });

  test('a new session opens on its first exercise', () async {
    final (FakeConvexClient _, AppDeps d) = await _store();
    _openUpper(d, 1000);
    d.store.finish(endedAt: 1000);
    d.store.begin(focus: 'Legs', prepared: <Exercise>[
      Exercise(id: 'a', name: 'A', sets: <SetEntry>[SetEntry(reps: 1, kg: 1)]),
      Exercise(id: 'b', name: 'B', sets: <SetEntry>[SetEntry(reps: 1, kg: 1)]),
    ]);
    expect(d.store.curEx, 0);
  });

  group('Home line', () {
    Future<AppDeps> home(WidgetTester t, int agoMin) async {
      t.view.physicalSize = const Size(800, 2000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final (FakeConvexClient _, AppDeps d) = await openHome(t);
      final int now = DateTime.now().millisecondsSinceEpoch;
      _openUpper(d, now - agoMin * 60000);
      await t.pumpWidget(MaterialApp(home: HomeScreen(deps: d, nowMs: now)));
      await t.pump();
      return d;
    }

    testWidgets('no line when the last set is under 3 hours old', (WidgetTester t) async {
      await home(t, 150);
      expect(find.byKey(const ValueKey<String>('stale-session-line')), findsNothing);
    });

    testWidgets('over 3 hours: the line shows; Finish asks, then finishes at the last set', (WidgetTester t) async {
      final AppDeps d = await home(t, 200);
      final int last = d.store.lastSetAt!;
      expect(find.text('Last set ${weekdayOf(last)} ${clockOf(last)}. Finish it?'), findsOneWidget);
      final String id = d.store.active!.id;
      await t.tap(find.byKey(const ValueKey<String>('stale-session-finish')));
      await t.pumpAndSettle();
      expect(find.text('Finish the session at ${clockOf(last)}, the time of its last set?'), findsOneWidget);
      expect(d.store.active, isNotNull); // asked first
      await t.tap(find.byKey(const ValueKey<String>('stale-finish-confirm')));
      await t.pumpAndSettle();
      expect(d.store.active, isNull);
      expect(d.store.sessionById(id)!.endedAt, last);
      expect(find.byKey(const ValueKey<String>('stale-session-line')), findsNothing);
    });
  });
}

Future<(FakeConvexClient, AppDeps)> _store() async {
  final FakeConvexClient fake = FakeConvexClient();
  return (fake, await testDeps(fake));
}
