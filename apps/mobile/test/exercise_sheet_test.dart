import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opengym/app/deps.dart';
import 'package:opengym/models.dart';
import 'package:opengym/screens/chat_screen.dart';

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
    testWidgets('opens the one chat about this exercise: pinned, a new thread, an empty composer with the hint', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps d) = await _open(t, flatAbs());
      await _tapKey(t, 'understanding-not');
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await _go(t);
      expect(find.byType(ChatScreen), findsOneWidget);
      expect(find.byKey(_k('exercise-detail')), findsNothing);
      expect(d.coach.chatContext?.screen, 'my_exercise');
      expect(d.coach.chatContext?.userExerciseId, 'ux:flat abs');
      expect(find.text('Exercise \u00b7 Flat abs'), findsOneWidget); // the pin line
      expect(find.text('What do you really do?'), findsOneWidget); // the composer hint
      expect(t.widget<TextField>(find.byType(TextField).last).controller!.text, isEmpty);
      expect(fake.sentContexts, isEmpty); // nothing is sent for him
      expect(fake.calls.where((String c) => c.startsWith('defineExercise')), isEmpty);
    });

    testWidgets('his first message carries the exercise context', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _open(t, flatAbs());
      await _tapKey(t, 'understanding-not');
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await _go(t);
      await t.enterText(find.byType(TextField).last, 'I do it on the flat floor');
      await t.pump();
      await t.tap(find.byKey(_k('composer-send')));
      await _go(t);
      expect(fake.sentContexts.single!.screen, 'my_exercise');
      expect(fake.sentContexts.single!.userExerciseId, 'ux:flat abs');
    });

    testWidgets('a draft_exercise card shows old -> new, Approve is sent once, the applied state shows Changed', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _open(t, flatAbs());
      await _tapKey(t, 'understanding-not');
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await _go(t);
      await t.enterText(find.byType(TextField).last, 'knees bent, curl up');
      await t.pump();
      await t.tap(find.byKey(_k('composer-send')));
      await _go(t);
      final String thread = fake.serverThreads.keys.single;
      const ExerciseDraft draft = ExerciseDraft(title: 'Floor crunch', changes: <ExerciseDraftChange>[
        ExerciseDraftChange(label: 'Name', from: 'Flat abs', to: 'Floor crunch'),
        ExerciseDraftChange(label: 'Movement', to: 'Lie on the floor, curl the shoulders up.'),
      ]);
      fake.exerciseDrafted(thread, 'Here is what I understood.', draft);
      await _go(t);
      expect(find.text('Exercise'), findsOneWidget);
      expect(find.text('Floor crunch'), findsOneWidget);
      expect(find.text('Flat abs \u2192 Floor crunch'), findsOneWidget);
      expect(find.text('Lie on the floor, curl the shoulders up.'), findsOneWidget);
      expect(find.text('Approve'), findsOneWidget);
      await t.tap(find.text('Approve'));
      await _go(t);
      expect(fake.sentAnswers.where((ChatAnswer? a) => a?.id == 'approve'), hasLength(1));
      expect(fake.sentContexts.last!.screen, 'my_exercise');
      fake.exerciseDrafted(thread, 'x', ExerciseDraft(title: 'Floor crunch', changes: draft.changes, state: 'applied'));
      await _go(t);
      expect(find.byKey(_k('log-draft-logged')), findsWidgets);
      expect(find.text('Changed'), findsWidgets);
      expect(find.byKey(_k('log-end')), findsOneWidget); // "Changed" and Close
    });
  });
}
