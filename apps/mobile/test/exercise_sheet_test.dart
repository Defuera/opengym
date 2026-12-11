import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opengym/app/deps.dart';
import 'package:opengym/models.dart';
import 'package:opengym/screens/chat_screen.dart';
import 'package:opengym/widgets/understanding_card.dart';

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

Future<void> _tapKey(WidgetTester t, String key) async {
  final Finder f = find.byKey(_k(key));
  await t.ensureVisible(f);
  await t.pump();
  await t.tap(f);
  await _go(t);
}

void main() {
  group('the three states', () {
    testWidgets('confirmed: label, picture, name, a card with the text and chips, an edit link, no badge', (WidgetTester t) async {
      await _open(t, flatAbs(understanding: 'person'));
      expect(plain(t, _k('exercise-label')), 'EXERCISE');
      expect(find.byKey(_k('exercise-picture')), findsOneWidget);
      expect(plain(t, _k('exercise-my-name')), 'Flat abs');
      expect(find.text(abWheel.movement), findsOneWidget);
      for (final String m in abWheel.muscles) {
        expect(find.text(m), findsOneWidget);
      }
      expect(find.byKey(_k('understanding-chips')), findsOneWidget);
      expect(find.byKey(_k('understanding-guess-label')), findsNothing);
      expect(find.byKey(_k('understanding-right')), findsNothing);
      expect(find.text('Edit with the coach \u203a'), findsOneWidget);
      expect(find.byKey(_k('needs-input-badge')), findsNothing);
      expect(find.byKey(_k('describe-button')), findsNothing);
    });

    testWidgets('guess: a label in the card, "Yes, that\'s right" at the right, the edit link, no badge', (WidgetTester t) async {
      await _open(t, flatAbs());
      expect(find.text("The coach's guess"), findsOneWidget);
      expect(find.text("Yes, that's right"), findsOneWidget);
      expect(find.text(abWheel.movement), findsOneWidget);
      expect(find.text('Edit with the coach \u203a'), findsOneWidget);
      expect(find.byKey(_k('needs-input-badge')), findsNothing);
      final Rect card = t.getRect(find.byType(UnderstandingCard));
      final Rect yes = t.getRect(find.byKey(_k('understanding-right')));
      expect(card.contains(yes.center), isTrue);
      expect(yes.right, greaterThan(card.center.dx + card.width / 4)); // on the right
    });

    testWidgets('needs input: no card, the line, the orange badge after the name, the main button', (WidgetTester t) async {
      await _open(t, flatAbs(exercise: null));
      expect(find.byType(UnderstandingCard), findsNothing);
      expect(find.text('The coach needs your input to describe this exercise.'), findsOneWidget);
      expect(find.byKey(_k('needs-input-badge')), findsOneWidget);
      expect(t.getSize(find.byKey(_k('needs-input-badge'))), const Size(48, 48));
      expect(find.text('Describe it to the coach'), findsOneWidget);
      expect(find.text('Edit with the coach \u203a'), findsNothing);
      final Rect name = t.getRect(find.byKey(_k('exercise-my-name')));
      final Rect badge = t.getRect(find.byKey(_k('needs-input-badge')));
      expect(badge.center.dx, greaterThan(name.left)); // on the name line
      expect((badge.center.dy - name.center.dy).abs(), lessThan(24));
    });

    testWidgets('an exercise with an empty movement needs input too', (WidgetTester t) async {
      await _open(t, flatAbs(exercise: const LibraryExercise(exerciseId: 'cat:x', name: 'Ab Wheel Rollout')));
      expect(find.byKey(_k('describe-button')), findsOneWidget);
      expect(find.byKey(_k('needs-input-badge')), findsOneWidget);
    });

    testWidgets('a long name keeps its last word and the badge together', (WidgetTester t) async {
      await _open(t, const MyExercise(userExerciseId: 'ux:flat abs', myName: 'Biceps curl with a long name lateral'));
      final Rect badge = t.getRect(find.byKey(_k('needs-input-badge')));
      final Rect name = t.getRect(find.byKey(_k('exercise-my-name')));
      expect(badge.right, lessThanOrEqualTo(name.right + 0.5));
    });

    testWidgets('the sheet has no close button, no note, no name field, no old paragraph', (WidgetTester t) async {
      await _open(t, flatAbs(note: 'on a mat'));
      expect(find.byKey(_k('og-sheet-close')), findsNothing);
      expect(find.byIcon(Icons.close), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('My note'), findsNothing);
      expect(find.text('on a mat'), findsNothing);
      expect(find.byKey(_k('rename-save')), findsNothing);
      expect(find.byKey(_k('wrong-use-line')), findsNothing);
      expect(find.text('This is not what I do'), findsNothing);
      expect(find.byKey(_k('og-sheet-handle')), findsOneWidget);
    });
  });

  group('actions', () {
    testWidgets("\"Yes, that's right\" confirms once, then the guess label is gone", (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _open(t, flatAbs());
      await _tapKey(t, 'understanding-right');
      expect(fake.calls.where((String c) => c.startsWith('confirmExercise')), <String>['confirmExercise:ux:flat abs']);
      expect(find.text("The coach's guess"), findsNothing);
      expect(find.text("Yes, that's right"), findsNothing);
      expect(find.text('Edit with the coach \u203a'), findsOneWidget);
    });

    testWidgets('a failed confirm says so and keeps the guess', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _open(t, flatAbs());
      fake.online = false;
      await _tapKey(t, 'understanding-right');
      expect(find.byKey(_k('detail-error')), findsOneWidget);
      expect(find.byKey(_k('understanding-right')), findsOneWidget);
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

  group('picture', () {
    testWidgets('full content width, 224 high', (WidgetTester t) async {
      await _open(t, flatAbs());
      final Size box = t.getSize(find.byKey(_k('exercise-picture-box')));
      expect(box.height, 224);
      expect(box.width, 390 - 40);
    });

    testWidgets('a new picture is being drawn: the old one stays with a small note', (WidgetTester t) async {
      await _open(t, flatAbs(art: const MyExerciseArt(status: 'pending', url: 'https://x.test/old.png')));
      expect(find.byKey(_k('exercise-picture')), findsOneWidget);
      expect(find.text('Drawing a new picture'), findsOneWidget);
    });

    testWidgets('no picture yet: the box says so, no note', (WidgetTester t) async {
      await _open(t, flatAbs(art: const MyExerciseArt()));
      expect(find.byKey(_k('exercise-picture-none')), findsOneWidget);
      expect(find.text('No picture yet'), findsOneWidget);
      expect(find.text('Drawing a new picture'), findsNothing);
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
      expect(find.text('The coach needs your input to describe this exercise.'), findsOneWidget);
    });

    testWidgets('offline with nothing loaded: a plain line', (WidgetTester t) async {
      tallPhone(t);
      final FakeConvexClient fake = FakeConvexClient();
      final AppDeps d = await exerciseDeps(t, fake, connected: false);
      await openSheet(t, d, name: 'Flat abs');
      expect(plain(t, _k('exercise-sheet-wait')), 'Offline. This opens when the connection is back.');
    });
  });

  group('the exercise chat', () {
    testWidgets('opens the one chat about this exercise: pinned, a new thread, an empty composer with the hint', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps d) = await _open(t, flatAbs());
      await _tapKey(t, 'edit-with-coach');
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

    testWidgets('"Describe it to the coach" and the badge open the same chat', (WidgetTester t) async {
      for (final String key in <String>['describe-button', 'needs-input-badge']) {
        final (FakeConvexClient _, AppDeps d) = await _open(t, flatAbs(exercise: null));
        await _tapKey(t, key);
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await _go(t);
        expect(find.byType(ChatScreen), findsOneWidget, reason: key);
        expect(d.coach.chatContext?.userExerciseId, 'ux:flat abs');
        await t.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('his first message carries the exercise context', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _open(t, flatAbs());
      await _tapKey(t, 'edit-with-coach');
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
      await _tapKey(t, 'edit-with-coach');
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
      expect(find.byKey(_k('log-end')), findsNothing); // the card says Changed; no Close (2026-12-11)
    });
  });
}
