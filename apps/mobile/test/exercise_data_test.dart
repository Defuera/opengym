import 'dart:async';

import 'package:dartvex/dartvex.dart' as cx;
import 'package:flutter_test/flutter_test.dart';
import 'package:opengym/data/convex_client.dart';
import 'package:opengym/data/convex_codec.dart';
import 'package:opengym/exercise_text.dart';
import 'package:opengym/models.dart';
import 'package:opengym/stores/exercise_store.dart';

import 'support/exercise_fixtures.dart';
import 'support/fake_convex_client.dart';

class _Caller implements cx.ConvexFunctionCaller {
  final List<Map<String, dynamic>> calls = <Map<String, dynamic>>[];
  Object? actionResult;
  Object? actionError;

  @override
  Future<dynamic> mutate(String name, [Map<String, dynamic> args = const <String, dynamic>{}, cx.OptimisticUpdate? o]) async {
    calls.add(<String, dynamic>{'fn': name, ...args});
  }

  @override
  Future<dynamic> action(String name, [Map<String, dynamic> args = const <String, dynamic>{}]) async {
    calls.add(<String, dynamic>{'fn': name, ...args});
    final Object? e = actionError;
    if (e != null) {
      throw e;
    }
    return actionResult;
  }

  @override
  cx.ConvexSubscription subscribe(String name, [Map<String, dynamic> args = const <String, dynamic>{}]) {
    calls.add(<String, dynamic>{'fn': name, ...args});
    return cx.ConvexSubscription(stream: const Stream<cx.QueryResult>.empty(), onCancel: () async {});
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

DartvexConvexClient _client(_Caller c) =>
    DartvexConvexClient(caller: c, token: 't', connectionStates: const Stream<ConvexLink>.empty());

const Map<String, dynamic> _item = <String, dynamic>{
  'userExerciseId': 'ux:flat abs',
  'myName': 'Flat abs',
  'myNote': null,
  'understanding': 'ai',
  'exercise': <String, dynamic>{
    'exerciseId': 'cat:ab-wheel',
    'name': 'Ab Wheel Rollout',
    'movement': 'Roll out and back.',
    'muscles': <dynamic>['abs'],
    'equipment': null,
    'measure': null,
    'private': false,
    'rev': 3.0,
  },
  'timesLogged': 5.0,
  'lastDone': '2026-12-01',
  'art': <String, dynamic>{'status': 'pending', 'url': 'https://x.test/old.png'},
  'possiblySameAs': <dynamic>[<String, dynamic>{'userExerciseId': 'ux:abs', 'myName': 'Abs'}],
  'merged': <dynamic>[],
  'mergedInto': null,
  'archived': false,
};

void main() {
  group('codec', () {
    test('decodes an item of the list', () {
      final MyExercise e = decodeMyExercises(<dynamic>[_item]).single;
      expect(e.userExerciseId, 'ux:flat abs');
      expect(e.myNote, isNull);
      expect(e.checkedByPerson, isFalse);
      expect(e.exercise!.name, 'Ab Wheel Rollout');
      expect(e.exercise!.rev, 3);
      expect(e.hasDescription, isTrue);
      expect(e.timesLogged, 5);
      expect(e.art.drawing, isTrue);
      expect(e.art.url, 'https://x.test/old.png');
      expect(e.possiblySameAs.single.myName, 'Abs');
      expect(e.otherName, 'Ab Wheel Rollout');
    });

    test('an item with no exercise, and odd input, never throws', () {
      final MyExercise e = decodeMyExercise(<String, dynamic>{'userExerciseId': 'u', 'myName': 'X', 'exercise': null, 'art': null});
      expect(e.exercise, isNull);
      expect(e.hasDescription, isFalse);
      expect(e.understanding, 'ai');
      expect(e.art.status, 'none');
      expect(decodeMyExerciseOrNull(null), isNull);
      expect(decodeMyExercises('nonsense'), isEmpty);
    });

    test('the library name equal to the person name is not shown twice', () {
      final MyExercise e = decodeMyExercise(<String, dynamic>{
        'userExerciseId': 'u',
        'myName': 'leg  press',
        'exercise': <String, dynamic>{'exerciseId': 'c', 'name': 'Leg  Press', 'movement': ''},
      });
      expect(e.otherName, isNull);
      expect(decodeMyExercise(<String, dynamic>{'myName': 'Leg Press', 'exercise': <String, dynamic>{'name': 'leg press'}}).otherName, isNull);
    });

  });

  group('exercise draft', () {
    test('a message with an exercise proposal decodes to a draft, not a plan or a log', () {
      final Message m = Message.fromJson(<String, dynamic>{
        'id': 'a',
        'threadId': 't',
        'role': 'assistant',
        'text': 'x',
        'proposal': <String, dynamic>{
          'type': 'exercise',
          'title': 'Floor crunch',
          'state': 'open',
          'changes': <dynamic>[
            <String, dynamic>{'label': 'Name', 'from': 'Flat abs', 'to': 'Floor crunch'},
            <String, dynamic>{'label': 'Movement', 'to': 'Curl up.'},
          ],
        },
      });
      expect(m.proposal, isNull);
      expect(m.logDraft, isNull);
      expect(m.exerciseDraft!.open, isTrue);
      expect(m.exerciseDraft!.rows, <(String, String)>[('Name', 'Flat abs \u2192 Floor crunch'), ('Movement', 'Curl up.')]);
    });
  });

  group('client calls', () {
    test('send the arguments of the contract', () async {
      final _Caller c = _Caller();
      final DartvexConvexClient k = _client(c);
      await k.ensureExercise('Flat abs');
      await k.renameExercise('ux:1', 'New');
      await k.setExerciseNote('ux:1', 'my words');
      await k.confirmExercise('ux:1');
      await k.mergeExercise('ux:1', 'ux:2');
      await k.unmergeExercise('ux:1');
      await k.archiveExercise('ux:1');
      await k.archiveExercise('ux:1', archived: false);
      expect(c.calls.map((Map<String, dynamic> m) => m['fn']), <String>[
        'commands/userExercises:ensure',
        'commands/userExercises:rename',
        'commands/userExercises:setNote',
        'commands/userExercises:confirm',
        'commands/userExercises:merge',
        'commands/userExercises:unmerge',
        'commands/userExercises:archive',
        'commands/userExercises:archive',
      ]);
      expect(c.calls[0], <String, dynamic>{'fn': 'commands/userExercises:ensure', 'token': 't', 'name': 'Flat abs'});
      expect(c.calls[1]['myName'], 'New');
      expect(c.calls[2]['note'], 'my words');
      expect(c.calls[4]['into'], 'ux:2');
      expect(c.calls[6]['archived'], true);
      expect(c.calls[7]['archived'], false);
    });

  });

  group('ExerciseStore', () {
    test('ensure goes out at once when connected and is not repeated while in flight', () async {
      final FakeConvexClient fake = FakeConvexClient();
      final ExerciseStore s = ExerciseStore(client: fake, isConnected: () => true);
      s.ensure('Flat  Abs');
      s.ensure('flat abs');
      await Future<void>.delayed(Duration.zero);
      expect(fake.calls.where((String x) => x.startsWith('ensureExercise')), <String>['ensureExercise:Flat  Abs']);
      expect(s.pendingCount, 0);
    });

    test('offline: ensure waits, then retryPending sends; a failure stays pending', () async {
      final FakeConvexClient fake = FakeConvexClient();
      bool up = false;
      final ExerciseStore s = ExerciseStore(client: fake, isConnected: () => up);
      s.ensure('Curl');
      await Future<void>.delayed(Duration.zero);
      expect(fake.calls.where((String x) => x.startsWith('ensureExercise')), isEmpty);
      expect(s.pendingCount, 1);
      up = true;
      fake.online = false;
      s.retryPending();
      await Future<void>.delayed(Duration.zero);
      expect(s.pendingCount, 1);
      fake.online = true;
      s.retryPending();
      await Future<void>.delayed(Duration.zero);
      expect(s.pendingCount, 0);
      expect(fake.calls.where((String x) => x == 'ensureExercise:Curl'), isNotEmpty);
    });

    test('ensure never throws and ignores empty or long names', () async {
      final FakeConvexClient fake = FakeConvexClient()..online = false;
      final ExerciseStore s = ExerciseStore(client: fake, isConnected: () => true);
      s.ensure('  ');
      s.ensure('x' * 81);
      s.ensure('Row');
      await Future<void>.delayed(Duration.zero);
      expect(s.pendingCount, 1);
    });

    test('start follows the list, stop ends it', () async {
      final FakeConvexClient fake = FakeConvexClient();
      final ExerciseStore s = ExerciseStore(client: fake, isConnected: () => true);
      s.start();
      fake.myExercises.set(<MyExercise>[flatAbs(), legPress()]);
      await Future<void>.delayed(Duration.zero);
      expect(s.items, hasLength(2));
      expect(s.loading, isFalse);
      s.stop();
      fake.myExercises.set(<MyExercise>[flatAbs()]);
      await Future<void>.delayed(Duration.zero);
      expect(s.items, hasLength(2));
    });

  });

  group('texts', () {
    test('stats line', () {
      expect(exerciseStats(flatAbs()), '5 times · last 1 Dec 2026');
      expect(exerciseStats(legPress(times: 1)), '1 time · last 28 Nov 2026');
      expect(exerciseStats(const MyExercise(userExerciseId: 'u', myName: 'x')), 'Not done yet');
    });

    test('search matches both names in any case', () {
      expect(exerciseMatches(flatAbs(), 'ROLLOUT'), isTrue);
      expect(exerciseMatches(flatAbs(), 'flat'), isTrue);
      expect(exerciseMatches(flatAbs(), 'squat'), isFalse);
      expect(exerciseMatches(flatAbs(), ' '), isTrue);
    });
  });
}
