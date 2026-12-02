import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opengym/app/deps.dart';
import 'package:opengym/data/convex_types.dart';
import 'package:opengym/models.dart';
import 'package:opengym/widgets/coach_loader.dart';
import 'package:opengym/widgets/composer_bar.dart';

import 'support/exercise_fixtures.dart';
import 'support/exercise_host.dart';
import 'support/fake_convex_client.dart';

ValueKey<String> _k(String s) => ValueKey<String>(s);

Future<void> _go(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 300));
}

Future<(FakeConvexClient, AppDeps)> _open(WidgetTester t, MyExercise item, {bool connected = true, String? byName}) async {
  tallPhone(t);
  final FakeConvexClient fake = FakeConvexClient();
  fake.myExercises.set(<MyExercise>[item]);
  final AppDeps d = await exerciseDeps(t, fake, connected: connected);
  await openSheet(t, d, id: byName == null ? item.userExerciseId : null, name: byName);
  return (fake, d);
}

Future<void> _type(WidgetTester t, Finder f, String text) async {
  await t.enterText(f, text);
  await t.pump();
}

Future<void> _tapKey(WidgetTester t, String key) async {
  final Finder f = find.byKey(_k(key));
  await t.ensureVisible(f);
  await t.pump();
  await t.tap(f);
  await _go(t);
}

Future<void> _describe(WidgetTester t, String words) async {
  await _tapKey(t, 'understanding-not');
  await _type(t, find.descendant(of: find.byType(ComposerBar), matching: find.byType(TextField)), words);
  await t.tap(find.byKey(_k('composer-send')));
  await _go(t);
}

void main() {
  group('what the coach understands', () {
    testWidgets('a guess shows the library name, the movement, and two buttons', (WidgetTester t) async {
      await _open(t, flatAbs());
      expect(plain(t, _k('exercise-my-name')), 'Flat abs');
      expect(plain(t, _k('understanding-name')), 'The coach understands this as: Ab Wheel Rollout');
      expect(find.text(abWheel.movement), findsOneWidget);
      expect(find.byKey(_k('understanding-right')), findsOneWidget);
      expect(find.text('This is not what I do'), findsOneWidget);
      expect(find.byKey(_k('understanding-confirmed')), findsNothing);
      expect(find.byKey(_k('exercise-picture')), findsOneWidget);
    });

    testWidgets('Right confirms, then a quiet line and a Change link show', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _open(t, flatAbs());
      await _tapKey(t, 'understanding-right');
      expect(fake.calls, contains('confirmExercise:ux:flat abs'));
      expect(find.text('You confirmed this.'), findsOneWidget);
      expect(find.byKey(_k('understanding-change')), findsOneWidget);
      expect(find.byKey(_k('understanding-right')), findsNothing);
    });

    testWidgets('a confirmed exercise has no buttons, only the line and Change', (WidgetTester t) async {
      await _open(t, flatAbs(understanding: 'person'));
      expect(find.text('You confirmed this.'), findsOneWidget);
      expect(find.text('Change ›'), findsOneWidget);
      expect(find.byKey(_k('understanding-right')), findsNothing);
      expect(find.byKey(_k('understanding-not')), findsNothing);
    });

    testWidgets('no exercise: the plain "no description" line and a way to describe it', (WidgetTester t) async {
      await _open(t, flatAbs(exercise: null));
      expect(find.text('The coach has no description of this exercise yet.'), findsOneWidget);
      expect(find.byKey(_k('understanding-name')), findsNothing);
      expect(find.byKey(_k('understanding-right')), findsNothing);
      expect(find.text('Describe it'), findsOneWidget);
    });

    testWidgets('an exercise with an empty movement says the same', (WidgetTester t) async {
      await _open(t, flatAbs(exercise: const LibraryExercise(exerciseId: 'cat:x', name: 'Ab Wheel Rollout')));
      expect(find.text('The coach has no description of this exercise yet.'), findsOneWidget);
      expect(plain(t, _k('understanding-name')), contains('Ab Wheel Rollout'));
    });

    testWidgets('the wrong-use line is there', (WidgetTester t) async {
      await _open(t, flatAbs());
      expect(
        plain(t, _k('wrong-use-line')),
        'Doing a different exercise from now on? Swap it in the session instead. This screen corrects what this exercise has always been.',
      );
    });

    testWidgets('a failed confirm says so and changes nothing', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _open(t, flatAbs());
      fake.online = false;
      await _tapKey(t, 'understanding-right');
      expect(find.byKey(_k('detail-error')), findsOneWidget);
      expect(find.byKey(_k('understanding-right')), findsOneWidget);
    });
  });

  group('picture', () {
    testWidgets('a tap makes it big, another makes it small', (WidgetTester t) async {
      await _open(t, flatAbs());
      final double small = t.getSize(find.byKey(_k('exercise-picture'))).width;
      await _tapKey(t, 'exercise-picture-toggle');
      await t.pump(const Duration(milliseconds: 300));
      final double big = t.getSize(find.byKey(_k('exercise-picture'))).width;
      expect(big, greaterThan(small));
      expect(big, lessThanOrEqualTo(320));
    });

    testWidgets('a new picture is being drawn: the old one stays with a small note', (WidgetTester t) async {
      await _open(t, flatAbs(art: const MyExerciseArt(status: 'pending', url: 'https://x.test/old.png')));
      expect(find.byKey(_k('exercise-picture')), findsOneWidget);
      expect(find.text('Drawing a new picture'), findsOneWidget);
    });

    testWidgets('no picture yet: a quiet box, no note', (WidgetTester t) async {
      await _open(t, flatAbs(art: const MyExerciseArt()));
      expect(find.byKey(_k('exercise-picture-none')), findsOneWidget);
      expect(find.text('Drawing a new picture'), findsNothing);
    });
  });

  group('note and name', () {
    testWidgets('my note: save appears when the words change, and sends them', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _open(t, flatAbs(note: 'on a mat'));
      expect(find.text('on a mat'), findsOneWidget);
      expect(find.byKey(_k('note-save')), findsNothing);
      await _type(t, find.descendant(of: find.byKey(_k('note-field')), matching: find.byType(TextField)), 'on a mat, feet hooked');
      await _tapKey(t, 'note-save');
      expect(fake.calls, contains('setExerciseNote:ux:flat abs:on a mat, feet hooked'));
      expect(find.byKey(_k('note-save')), findsNothing);
    });

    testWidgets('clearing the note sends an empty note', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _open(t, flatAbs(note: 'on a mat'));
      await _type(t, find.descendant(of: find.byKey(_k('note-field')), matching: find.byType(TextField)), '');
      await _tapKey(t, 'note-save');
      expect(fake.calls, contains('setExerciseNote:ux:flat abs:'));
    });

    testWidgets('rename: off until the name changes, says that history stays, sends the name', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _open(t, flatAbs());
      expect(find.text('Only your name for it changes. Your history stays.'), findsOneWidget);
      await t.ensureVisible(find.byKey(_k('rename-save')));
      await t.pump();
      await t.tap(find.byKey(_k('rename-save')));
      await _go(t);
      expect(fake.calls.where((String c) => c.startsWith('renameExercise')), isEmpty);
      await _type(t, find.descendant(of: find.byKey(_k('rename-field')), matching: find.byType(TextField)), 'Core on the floor');
      await _tapKey(t, 'rename-save');
      expect(fake.calls, contains('renameExercise:ux:flat abs:Core on the floor'));
      expect(plain(t, _k('exercise-my-name')), 'Core on the floor');
    });

    testWidgets('a merged exercise is listed, and Separate undoes the merge', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _open(t, flatAbs());
      fake.myExercises.set(<MyExercise>[
        const MyExercise(
          userExerciseId: 'ux:flat abs',
          myName: 'Flat abs',
          exercise: abWheel,
          merged: <ExerciseRef>[ExerciseRef(userExerciseId: 'ux:abs', myName: 'Abs')],
        ),
        const MyExercise(userExerciseId: 'ux:abs', myName: 'Abs', mergedInto: 'ux:flat abs'),
      ]);
      await _go(t);
      expect(find.text('Also logged as: Abs'), findsOneWidget);
      await _tapKey(t, 'separate-ux:abs');
      expect(fake.calls, contains('unmergeExercise:ux:abs'));
      expect(find.text('Also logged as: Abs'), findsNothing);
    });
  });

  group('archive', () {
    testWidgets('asks first: keep it does nothing', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _open(t, flatAbs());
      await _tapKey(t, 'archive-link');
      expect(find.text('Archive this exercise?'), findsOneWidget);
      await t.tap(find.text('Keep it'));
      await _go(t);
      expect(fake.calls.where((String c) => c.startsWith('archiveExercise')), isEmpty);
      expect(find.byKey(_k('exercise-detail')), findsOneWidget);
    });

    testWidgets('confirmed: archives and closes the sheet', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _open(t, flatAbs());
      await _tapKey(t, 'archive-link');
      await t.tap(find.byKey(_k('confirm-archive')));
      await _go(t);
      await t.pump(const Duration(milliseconds: 400));
      expect(fake.calls, contains('archiveExercise:ux:flat abs:true'));
      expect(find.byKey(_k('exercise-detail')), findsNothing);
    });
  });

  group('open by name from a session', () {
    testWidgets('no row yet: asks the server for one and then shows it', (WidgetTester t) async {
      tallPhone(t);
      final FakeConvexClient fake = FakeConvexClient();
      final AppDeps d = await exerciseDeps(t, fake);
      await openSheet(t, d, name: 'Flat abs');
      expect(fake.calls, contains('ensureExercise:Flat abs'));
      await _go(t);
      expect(find.byKey(_k('exercise-detail')), findsOneWidget);
      expect(find.text('The coach has no description of this exercise yet.'), findsOneWidget);
    });

    testWidgets('offline with nothing loaded: a plain line', (WidgetTester t) async {
      tallPhone(t);
      final FakeConvexClient fake = FakeConvexClient();
      final AppDeps d = await exerciseDeps(t, fake, connected: false);
      await openSheet(t, d, name: 'Flat abs');
      expect(plain(t, _k('exercise-sheet-wait')), 'Offline. This opens when the connection is back.');
    });
  });

  group('"This is not what I do"', () {
    testWidgets('describe step: the hint, the shared composer, and a way back', (WidgetTester t) async {
      await _open(t, flatAbs());
      await _tapKey(t, 'understanding-not');
      expect(find.text('Describe what you do: the equipment, how you start, how you move.'), findsOneWidget);
      expect(find.byType(ComposerBar), findsOneWidget);
      expect(find.byKey(_k('composer-mic')), findsOneWidget);
      expect(find.byKey(_k('composer-plus')), findsOneWidget);
      expect(find.byKey(_k('composer-camera')), findsOneWidget);
      await _tapKey(t, 'describe-back');
      expect(find.byKey(_k('exercise-detail')), findsOneWidget);
    });

    testWidgets('the coach call shows the loader, then up to 3 cards and the make card', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _open(t, flatAbs());
      fake.defineResult = sampleProposal;
      fake.defineGate = Completer<void>();
      await _describe(t, 'floor, legs up, I curl my hips');
      expect(fake.calls, contains('defineExercise:ux:flat abs:floor, legs up, I curl my hips:'));
      expect(find.byType(CoachLoader), findsOneWidget);
      fake.defineGate!.complete();
      await _go(t);
      expect(find.byType(CoachLoader), findsNothing);
      expect(find.text('Crunch'), findsOneWidget);
      expect(find.text('Lie on your back and curl your shoulders up.'), findsOneWidget);
      expect(find.text('Plank'), findsOneWidget);
      expect(find.text('You said you hold still on your elbows.'), findsOneWidget);
      expect(find.text('A new exercise from your words'), findsOneWidget);
      expect(t.widget<TextField>(find.byKey(_k('make-movement'))).controller!.text, sampleProposal.make.movement);
    });

    testWidgets('a candidate is saved with correct and the sheet shows the new understanding', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _open(t, flatAbs());
      fake.library['cat:crunch'] = sampleProposal.candidates.first.asLibrary();
      fake.defineResult = sampleProposal;
      await _describe(t, 'floor crunch');
      await t.tap(find.byKey(_k('candidate-0')));
      await _go(t);
      await _go(t);
      expect(fake.calls, contains('correctExercise:ux:flat abs:pick:cat:crunch'));
      expect(find.byKey(_k('exercise-detail')), findsOneWidget);
      expect(plain(t, _k('understanding-name')), 'The coach understands this as: Crunch');
      expect(find.text('You confirmed this.'), findsOneWidget);
      expect(find.text('Drawing a new picture'), findsOneWidget);
      // A pick is not "a new exercise from your words": no note is made.
      expect(fake.calls.where((String c) => c.startsWith('setExerciseNote')), isEmpty);
    });

    testWidgets('the written movement can be edited; their words become the note', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _open(t, flatAbs());
      fake.defineResult = sampleProposal;
      await _describe(t, 'floor, legs up, I curl my hips');
      await _type(t, find.byKey(_k('make-movement')), 'Lie flat and lift the hips.');
      await t.ensureVisible(find.byKey(_k('make-save')));
      await t.tap(find.byKey(_k('make-save')));
      await _go(t);
      await _go(t);
      expect(fake.calls, contains('correctExercise:ux:flat abs:make:Flat abs|Lie flat and lift the hips.'));
      expect(fake.calls, contains('setExerciseNote:ux:flat abs:floor, legs up, I curl my hips'));
      expect(plain(t, _k('understanding-name')), 'The coach understands this as: Flat abs');
      expect(find.text('Lie flat and lift the hips.'), findsOneWidget);
    });

    testWidgets('an existing note is kept: the words do not replace it', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _open(t, flatAbs(note: 'my own words'));
      fake.defineResult = sampleProposal;
      await _describe(t, 'something else');
      await t.ensureVisible(find.byKey(_k('make-save')));
      await t.tap(find.byKey(_k('make-save')));
      await _go(t);
      await _go(t);
      expect(fake.calls.where((String c) => c.startsWith('correctExercise')), hasLength(1));
      expect(fake.calls.where((String c) => c.startsWith('setExerciseNote')), isEmpty);
    });

    testWidgets('the coach does not answer: the plain card, then Try again works', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _open(t, flatAbs());
      fake.defineError = const ConvexCallException('boom');
      await _describe(t, 'floor crunch');
      expect(find.text('The coach did not answer.'), findsOneWidget);
      expect(find.byKey(_k('coach-try-again')), findsOneWidget);
      fake
        ..defineError = null
        ..defineResult = sampleProposal;
      await t.tap(find.byKey(_k('coach-try-again')));
      await _go(t);
      expect(fake.calls.where((String c) => c.startsWith('defineExercise')), hasLength(2));
      expect(find.text('Crunch'), findsOneWidget);
    });

    testWidgets('after a failure the words can be changed', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _open(t, flatAbs());
      fake.defineError = const ConvexCallException('boom');
      await _describe(t, 'floor crunch');
      await t.tap(find.text('Change my words'));
      await _go(t);
      expect(find.byType(ComposerBar), findsOneWidget);
      expect(find.text('floor crunch'), findsOneWidget);
    });

    testWidgets('offline: says so and does not ask the coach', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _open(t, flatAbs(), connected: false);
      await _describe(t, 'floor crunch');
      expect(find.text('You are offline. The coach was not asked.'), findsOneWidget);
      expect(fake.calls.where((String c) => c.startsWith('defineExercise')), isEmpty);
    });

    testWidgets('a save that fails stays on the proposal with the reason', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _open(t, flatAbs());
      fake.defineResult = sampleProposal;
      await _describe(t, 'floor crunch');
      fake.failNext = const ConvexCallException('That did not save.');
      await t.tap(find.byKey(_k('candidate-0')));
      await _go(t);
      expect(find.text('That did not save.'), findsOneWidget);
      expect(find.text('Crunch'), findsOneWidget);
    });

    testWidgets('leaving while the coach works drops the late answer', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _open(t, flatAbs());
      fake.defineResult = sampleProposal;
      fake.defineGate = Completer<void>();
      await _describe(t, 'floor crunch');
      await t.tap(find.text('Change my words'));
      await _go(t);
      fake.defineGate!.complete();
      await _go(t);
      expect(find.text('Crunch'), findsNothing);
      expect(find.byType(ComposerBar), findsOneWidget);
    });
  });
}

extension on ExerciseCandidate {
  LibraryExercise asLibrary() => LibraryExercise(exerciseId: exerciseId, name: name, movement: movement);
}
