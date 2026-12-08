import 'package:flutter_test/flutter_test.dart';
import 'package:opengym/app/deps.dart';
import 'package:opengym/data/open_session_sync.dart';
import 'package:opengym/models.dart';
import 'package:opengym/stores/exercise_rename.dart';

import 'support/fake_convex_client.dart';
import 'support/test_deps.dart';

/// ADR-051 addendum (2026-12-08): an approved rename reaches the open session.
Exercise _ex(String name, {bool done = false, String? comment}) => Exercise(
      id: 'id-$name',
      name: name,
      comment: comment,
      sets: <SetEntry>[SetEntry(reps: 12, kg: 8, done: done), SetEntry(reps: 12, kg: 8)],
    );

const ExerciseDraft _draft = ExerciseDraft(title: 'Standing Dumbbell Lateral Raise', changes: <ExerciseDraftChange>[
  ExerciseDraftChange(label: 'Name', from: 'Rear delts dumbell side raises', to: 'Standing Dumbbell Lateral Raise'),
  ExerciseDraftChange(label: 'Movement', to: 'Raise the arms to the sides.'),
]);

Future<(AppDeps, FakeConvexClient, OpenSessionSync)> _setup(List<Exercise> open, {List<Session> log = const <Session>[]}) async {
  final FakeConvexClient fake = FakeConvexClient();
  final AppDeps d = await testDeps(fake, sessions: log);
  d.store.begin(prepared: open);
  final OpenSessionSync sync = OpenSessionSync(client: fake, store: d.store, isConnected: () => true, delay: Duration.zero)..start();
  addTearDown(sync.stop);
  await sync.flush();
  fake.openPuts.clear();
  final ExerciseRename r = ExerciseRename(client: fake, store: d.store, art: d.art);
  d.coach.onExerciseApplied = (ExerciseDraft x) => r.onApplied(x);
  return (d, fake, sync);
}

/// The chat of the exercise opens, the card is drafted, then approved on this phone.
Future<void> _approve(AppDeps d, FakeConvexClient fake, ExerciseDraft draft) async {
  await d.coach.openPart(
      context: const ChatContext(screen: 'my_exercise', userExerciseId: 'ux:1'), line: 'Exercise', hint: '', composerHint: '');
  await d.coach.send('I do it standing');
  await pumpEventQueue();
  final String thread = fake.serverThreads.keys.single;
  fake.exerciseDrafted(thread, 'Here it is.', draft);
  await pumpEventQueue();
  fake.exerciseApplied(thread);
  await pumpEventQueue(times: 50);
}

void main() {
  test('approval renames the open exercise, keeps sets and the other exercise, and puts once', () async {
    final (AppDeps d, FakeConvexClient fake, OpenSessionSync sync) = await _setup(
        <Exercise>[_ex('Rear delts dumbell side raises', done: true, comment: 'felt ok'), _ex('Squat')]);
    d.coach.start();
    await _approve(d, fake, _draft);
    await sync.flush();
    final List<Exercise> list = d.store.active!.exercises;
    expect(list[0].name, 'Standing Dumbbell Lateral Raise');
    expect(list[0].id, 'id-Rear delts dumbell side raises');
    expect(list[0].sets.map((SetEntry s) => s.done), <bool>[true, false]);
    expect(list[0].sets.first.reps, 12);
    expect(list[0].comment, 'felt ok');
    expect(list[1].name, 'Squat');
    expect(fake.openPuts, hasLength(1));
    expect((fake.openPuts.single['exercises'] as List<dynamic>).map((dynamic e) => (e as Map<String, dynamic>)['name']),
        <String>['Standing Dumbbell Lateral Raise', 'Squat']);
    expect(d.store.activeDirty, isFalse);
  });

  test('the key is the server key: case and spaces do not matter, a partial name does not match', () async {
    final (AppDeps d, FakeConvexClient fake, _) = await _setup(<Exercise>[
      _ex('  rear DELTS  dumbell   side raises '),
      _ex('Rear delts dumbell side'),
      _ex('Rear delts dumbell side raises extra'),
    ]);
    d.coach.start();
    await _approve(d, fake, _draft);
    expect(d.store.active!.exercises.map((Exercise e) => e.name),
        <String>['Standing Dumbbell Lateral Raise', 'Rear delts dumbell side', 'Rear delts dumbell side raises extra']);
  });

  test('finished sessions are renamed too, with no write queued for them, and the other names stay', () async {
    final Session old = Session(
        id: 'old',
        kind: 'gym',
        type: 'Gym',
        startedAt: 1,
        endedAt: 2,
        exercises: <Exercise>[_ex('Rear delts dumbell side raises', done: true), _ex('Squat', done: true)],
        skipped: <SkippedExercise>[const SkippedExercise(name: 'rear delts dumbell side raises', planned: <SetEntry>[])]);
    final (AppDeps d, FakeConvexClient fake, _) = await _setup(<Exercise>[_ex('Rear delts dumbell side raises')], log: <Session>[old]);
    int edited = 0;
    int saved = 0;
    d.store.onSessionEdited = (String _) => edited++;
    d.store.onSessionSaved = (String _) => saved++;
    final int callsBefore = fake.calls.length;
    d.coach.start();
    await _approve(d, fake, _draft);
    expect(d.store.active!.exercises.single.name, 'Standing Dumbbell Lateral Raise');
    final Session s = d.store.sessions.single;
    expect(s.exercises.map((Exercise e) => e.name), <String>['Standing Dumbbell Lateral Raise', 'Squat']);
    expect(s.exercises.first.sets.first.done, isTrue);
    expect(s.skipped!.single.name, 'Standing Dumbbell Lateral Raise');
    expect(edited, 0);
    expect(saved, 0);
    expect(fake.calls.skip(callsBefore).where((String c) => c.contains('ession') && c != 'putOpenSession'), isEmpty);
  });

  test('a draft with no name change renames nothing', () async {
    final (AppDeps d, FakeConvexClient fake, _) = await _setup(<Exercise>[_ex('Rear delts dumbell side raises')]);
    d.coach.start();
    await _approve(
        d,
        fake,
        const ExerciseDraft(title: 'x', changes: <ExerciseDraftChange>[ExerciseDraftChange(label: 'Movement', to: 'Raise.')]));
    expect(d.store.active!.exercises.single.name, 'Rear delts dumbell side raises');
    expect(fake.openPuts, isEmpty);
  });

  test('an older name of the exercise, which the server resolves to it, is renamed too', () async {
    final _AliasClient fake = _AliasClient();
    final AppDeps d = await testDeps(fake);
    d.store.begin(prepared: <Exercise>[_ex('Side raises'), _ex('Squat')]);
    await ExerciseRename(client: fake, store: d.store).onApplied(_draft);
    expect(d.store.active!.exercises.map((Exercise e) => e.name), <String>['Standing Dumbbell Lateral Raise', 'Squat']);
  });

  test('the picture of the old name shows under the new name until the new one is ready', () async {
    final FakeConvexClient fake = FakeConvexClient();
    final AppDeps d = await testDeps(fake);
    d.store.begin(prepared: <Exercise>[_ex('Rear delts dumbell side raises')]);
    fake.art.set(<String, ExerciseArt>{
      'rear delts dumbell side raises': const ExerciseArt(name: 'Rear delts dumbell side raises', status: 'ready', url: 'https://art/old.png'),
    });
    d.art.track(<String>['Rear delts dumbell side raises']);
    await pumpEventQueue();
    expect(d.art.urlFor('Rear delts dumbell side raises'), 'https://art/old.png');
    await ExerciseRename(client: fake, store: d.store, art: d.art).onApplied(_draft);
    expect(d.art.urlFor('Standing Dumbbell Lateral Raise'), 'https://art/old.png');
    // The screen now tracks the new name; the server makes its art and the new picture wins.
    d.art.track(<String>['Standing Dumbbell Lateral Raise']);
    fake.art.set(<String, ExerciseArt>{
      'standing dumbbell lateral raise': const ExerciseArt(name: 'Standing Dumbbell Lateral Raise', status: 'ready', url: 'https://art/new.png'),
    });
    await pumpEventQueue();
    expect(d.art.urlFor('standing  dumbbell lateral raise'), 'https://art/new.png');
  });
}

/// The server resolves the old alias "Side raises" to the renamed exercise.
class _AliasClient extends FakeConvexClient {
  @override
  Stream<MyExercise?> watchMyExercise({String? userExerciseId, String? name}) => Stream<MyExercise?>.value(
      name == 'Side raises' ? const MyExercise(userExerciseId: 'ux:1', myName: 'Standing Dumbbell Lateral Raise') : null);
}
