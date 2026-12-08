import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opengym/app/deps.dart';
import 'package:opengym/data/convex_types.dart';
import 'package:opengym/data/in_memory_about_repository.dart';
import 'package:opengym/models.dart';
import 'package:opengym/screens/about_me_screen.dart';
import 'package:opengym/screens/my_exercises_screen.dart';
import 'package:opengym/stores/about_store.dart';
import 'package:opengym/stores/context_store.dart';

import 'support/about_fixtures.dart';
import 'support/exercise_fixtures.dart';
import 'support/exercise_host.dart';
import 'support/fake_convex_client.dart';
import 'support/dismiss_sheet.dart';

ValueKey<String> _k(String s) => ValueKey<String>(s);

Future<void> _go(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 300));
}

const ExerciseRef _absRef = ExerciseRef(userExerciseId: 'ux:abs', myName: 'Abs');

/// Flat abs (5 times, a guess, maybe the same as Abs), Abs (2 times) and Leg press (12 times, confirmed).
List<MyExercise> _list() => <MyExercise>[
      const MyExercise(
        userExerciseId: 'ux:flat abs',
        myName: 'Flat abs',
        exercise: abWheel,
        timesLogged: 5,
        lastDone: '2026-12-01',
        possiblySameAs: <ExerciseRef>[_absRef],
      ),
      const MyExercise(userExerciseId: 'ux:abs', myName: 'Abs', timesLogged: 2, lastDone: '2026-11-20'),
      legPress(),
    ];

Future<(FakeConvexClient, AppDeps)> _open(WidgetTester t, {List<MyExercise>? items, bool connected = true}) async {
  tallPhone(t);
  final FakeConvexClient fake = FakeConvexClient();
  if (items != null) {
    fake.myExercises.set(items);
  } else {
    fake.myExercises.value = null; // the server has not answered
  }
  final AppDeps d = await exerciseDeps(t, fake, connected: connected);
  await t.pumpWidget(MaterialApp(home: MyExercisesScreen(deps: d)));
  await _go(t);
  await settleImageList(t);
  return (fake, d);
}

Future<void> settleImageList(WidgetTester t) async {
  await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
  await t.pump();
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pump();
  await t.tap(f);
  await _go(t);
}

void main() {
  group('the list', () {
    testWidgets('a row: name, library name when it differs, stats; a tag only on a guess', (WidgetTester t) async {
      await _open(t, items: _list());
      expect(find.byKey(_k('my-exercise-ux:flat abs')), findsOneWidget);
      expect(find.text('Flat abs'), findsOneWidget);
      expect(find.text('Ab Wheel Rollout'), findsOneWidget);
      expect(find.text('5 times · last 1 Dec 2026'), findsOneWidget);
      expect(find.text('12 times · last 28 Nov 2026'), findsOneWidget);
      // "Leg press" and its library name "Leg Press" differ only in case: shown once.
      expect(find.text('Leg Press'), findsNothing);
      expect(find.text('Not checked'), findsNWidgets(3)); // the two tags and the filter chip
      expect(find.byKey(_k('not-checked-tag')), findsNWidgets(2));
      expect(find.descendant(of: find.byKey(_k('my-exercise-ux:leg press')), matching: find.byKey(_k('not-checked-tag'))), findsNothing);
    });

    testWidgets('search finds by either name, in any case', (WidgetTester t) async {
      await _open(t, items: _list());
      await t.enterText(find.byKey(_k('exercise-search')), 'ROLLOUT');
      await _go(t);
      expect(find.byKey(_k('my-exercise-ux:flat abs')), findsOneWidget);
      expect(find.byKey(_k('my-exercise-ux:leg press')), findsNothing);
      await t.enterText(find.byKey(_k('exercise-search')), 'leg');
      await _go(t);
      expect(find.byKey(_k('my-exercise-ux:leg press')), findsOneWidget);
      expect(find.byKey(_k('my-exercise-ux:abs')), findsNothing);
      await t.enterText(find.byKey(_k('exercise-search')), 'zzz');
      await _go(t);
      expect(find.text('Nothing found.'), findsOneWidget);
    });

    testWidgets('the filter "Not checked" is off at first and hides the confirmed ones', (WidgetTester t) async {
      await _open(t, items: _list());
      expect(find.byKey(_k('my-exercise-ux:leg press')), findsOneWidget);
      await t.tap(find.byKey(_k('filter-not-checked')));
      await _go(t);
      expect(find.byKey(_k('my-exercise-ux:leg press')), findsNothing);
      expect(find.byKey(_k('my-exercise-ux:flat abs')), findsOneWidget);
      expect(find.byKey(_k('my-exercise-ux:abs')), findsOneWidget);
      await t.tap(find.byKey(_k('filter-not-checked')));
      await _go(t);
      expect(find.byKey(_k('my-exercise-ux:leg press')), findsOneWidget);
    });

    testWidgets('empty, and offline with nothing loaded', (WidgetTester t) async {
      await _open(t, items: <MyExercise>[]);
      expect(find.text('No exercises yet.'), findsOneWidget);
    });

    testWidgets('offline before the first answer says it needs the link', (WidgetTester t) async {
      await _open(t, connected: false);
      expect(find.text('Your exercises load when you are connected.'), findsOneWidget);
    });

    testWidgets('a tap on a row opens the exercise sheet', (WidgetTester t) async {
      await _open(t, items: _list());
      await _tap(t, find.byKey(_k('my-exercise-ux:leg press')));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byKey(_k('exercise-label')), findsOneWidget);
      expect(find.byKey(_k('exercise-detail')), findsOneWidget);
      expect(plain(t, _k('exercise-my-name')), 'Leg press');
    });
  });

  group('needs input', () {
    testWidgets('the orange badge shows after the name of an exercise the coach cannot describe, and only there', (WidgetTester t) async {
      await _open(t, items: _list());
      Finder badge(String id) => find.descendant(of: find.byKey(_k('my-exercise-$id')), matching: find.byKey(_k('needs-input-mark')));
      expect(badge('ux:abs'), findsOneWidget);
      expect(badge('ux:flat abs'), findsNothing);
      expect(badge('ux:leg press'), findsNothing);
    });
  });

  group('merge', () {
    testWidgets('only a row with a suggestion has the line and the button', (WidgetTester t) async {
      await _open(t, items: _list());
      expect(find.text('Possibly the same as Abs'), findsOneWidget);
      expect(find.byKey(_k('merge-button')), findsOneWidget);
    });

    testWidgets('asks first and says which name stays: the one with more sessions', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _open(t, items: _list());
      await _tap(t, find.byKey(_k('merge-button')));
      expect(find.text('Merge these two?'), findsOneWidget);
      expect(plain(t, _k('merge-keeps')), 'Flat abs'); // 5 times against 2
      expect(fake.calls.where((String c) => c.startsWith('mergeExercise')), isEmpty);
      await t.tap(find.text('Not now'));
      await _go(t);
      expect(fake.calls.where((String c) => c.startsWith('mergeExercise')), isEmpty);
    });

    testWidgets('confirm merges the other into the kept one; the merged row leaves the list', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _open(t, items: _list());
      await _tap(t, find.byKey(_k('merge-button')));
      await t.tap(find.byKey(_k('merge-confirm')));
      await _go(t);
      await _go(t);
      expect(fake.calls, contains('mergeExercise:ux:abs:ux:flat abs'));
      expect(find.byKey(_k('my-exercise-ux:abs')), findsNothing);
      expect(find.byKey(_k('my-exercise-ux:flat abs')), findsOneWidget);
    });

    testWidgets('the person can flip which name stays', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _open(t, items: _list());
      await _tap(t, find.byKey(_k('merge-button')));
      await t.tap(find.byKey(_k('merge-flip')));
      await t.pump();
      expect(plain(t, _k('merge-keeps')), 'Abs');
      await t.tap(find.byKey(_k('merge-confirm')));
      await _go(t);
      await _go(t);
      expect(fake.calls, contains('mergeExercise:ux:flat abs:ux:abs'));
    });

    testWidgets('the suggestion sits on the smaller row: the bigger one still stays first', (WidgetTester t) async {
      final List<MyExercise> items = <MyExercise>[
        const MyExercise(
          userExerciseId: 'ux:abs',
          myName: 'Abs',
          timesLogged: 2,
          possiblySameAs: <ExerciseRef>[ExerciseRef(userExerciseId: 'ux:flat abs', myName: 'Flat abs')],
        ),
        flatAbs(),
      ];
      await _open(t, items: items);
      await _tap(t, find.byKey(_k('merge-button')));
      expect(plain(t, _k('merge-keeps')), 'Flat abs');
    });

    testWidgets('a merge the server refuses shows why and changes nothing', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _open(t, items: _list());
      await _tap(t, find.byKey(_k('merge-button')));
      fake.failNext = const ConvexCallException('Those two cannot be merged.');
      await t.tap(find.byKey(_k('merge-confirm')));
      await _go(t);
      expect(find.text('Those two cannot be merged.'), findsOneWidget);
      expect(find.byKey(_k('my-exercise-ux:abs')), findsOneWidget);
    });

    testWidgets('a merged name shows inside the kept exercise, and Separate brings it back to the list', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _open(t, items: _list());
      await _tap(t, find.byKey(_k('merge-button')));
      await t.tap(find.byKey(_k('merge-confirm')));
      await _go(t);
      await _go(t);
      await _tap(t, find.byKey(_k('my-exercise-ux:flat abs')));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Also logged as: Abs'), findsOneWidget);
      await _tap(t, find.byKey(_k('separate-ux:abs')));
      expect(fake.calls, contains('unmergeExercise:ux:abs'));
      await dismissSheet(t);
      await _go(t);
      await _go(t);
      expect(find.byKey(_k('my-exercise-ux:abs')), findsOneWidget);
    });
  });

  testWidgets('About me has a row "My exercises" that opens the screen', (WidgetTester t) async {
    tallPhone(t, h: 1600);
    final FakeConvexClient fake = FakeConvexClient()..myExercises.set(_list());
    final AppDeps d = await exerciseDeps(t, fake);
    final InMemoryAboutRepository repo = InMemoryAboutRepository(initial: sampleAbout());
    final AboutStore about = storeOn(repo);
    final ContextStore notes = await sampleNotes();
    await launch(t, AboutMeScreen(about: about, notes: notes, deps: d, exercises: AboutStore.knownExercises(const <String>[])));
    final Finder row = find.byKey(_k('my-exercises-row'));
    await t.scrollUntilVisible(row, 200);
    expect(find.text('My exercises'), findsOneWidget);
    await t.tap(row);
    await t.pumpAndSettle();
    expect(find.byType(MyExercisesScreen), findsOneWidget);
    expect(find.byKey(_k('my-exercise-ux:flat abs')), findsOneWidget);
  });
}
