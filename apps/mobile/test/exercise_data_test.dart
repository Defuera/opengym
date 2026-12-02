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

    test('decodes a proposal: at most 3 candidates, the make card, why when there is no movement', () {
      final ExerciseProposal p = decodeExerciseProposal(<String, dynamic>{
        'candidates': <dynamic>[
          for (int i = 0; i < 5; i++) <String, dynamic>{'exerciseId': 'cat:$i', 'name': 'N$i', 'movement': i == 1 ? '' : 'Move $i', 'why': 'Because $i'},
        ],
        'make': <String, dynamic>{'name': 'Mine', 'movement': 'Do it', 'muscles': <dynamic>['abs']},
        'path': 'ai',
      });
      expect(p.candidates, hasLength(3));
      expect(p.candidates[0].line, 'Move 0');
      expect(p.candidates[1].line, 'Because 1');
      expect(p.make.toArgs(), <String, dynamic>{'name': 'Mine', 'movement': 'Do it', 'muscles': <String>['abs']});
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
      await k.correctExercise('ux:1', pickId: 'cat:crunch');
      await k.correctExercise('ux:1', make: const ExerciseMake(name: 'Mine', movement: 'Do it'));
      await k.mergeExercise('ux:1', 'ux:2');
      await k.unmergeExercise('ux:1');
      await k.archiveExercise('ux:1');
      await k.archiveExercise('ux:1', archived: false);
      expect(c.calls.map((Map<String, dynamic> m) => m['fn']), <String>[
        'commands/userExercises:ensure',
        'commands/userExercises:rename',
        'commands/userExercises:setNote',
        'commands/userExercises:confirm',
        'commands/userExercises:correct',
        'commands/userExercises:correct',
        'commands/userExercises:merge',
        'commands/userExercises:unmerge',
        'commands/userExercises:archive',
        'commands/userExercises:archive',
      ]);
      expect(c.calls[0], <String, dynamic>{'fn': 'commands/userExercises:ensure', 'token': 't', 'name': 'Flat abs'});
      expect(c.calls[1]['myName'], 'New');
      expect(c.calls[2]['note'], 'my words');
      expect(c.calls[4]['pick'], <String, dynamic>{'exerciseId': 'cat:crunch'});
      expect(c.calls[4].containsKey('make'), isFalse);
      expect(c.calls[5]['make'], <String, dynamic>{'name': 'Mine', 'movement': 'Do it'});
      expect(c.calls[6]['into'], 'ux:2');
      expect(c.calls[8]['archived'], true);
      expect(c.calls[9]['archived'], false);
    });

    test('define is an action with the words and the files', () async {
      final _Caller c = _Caller()
        ..actionResult = <String, dynamic>{
          'candidates': <dynamic>[<String, dynamic>{'exerciseId': 'cat:x', 'name': 'X', 'movement': 'm', 'why': ''}],
          'make': <String, dynamic>{'name': 'Y', 'movement': 'ym'},
        };
      final ExerciseProposal p = await _client(c).defineExercise(userExerciseId: 'ux:1', words: 'I do this', fileIds: <String>['f1']);
      expect(p.candidates.single.name, 'X');
      expect(c.calls.single['words'], 'I do this');
      expect(c.calls.single['fileIds'], <String>['f1']);
      expect(c.calls.single['userExerciseId'], 'ux:1');
    });

    test('a failed action becomes a ConvexCallException without the server text', () async {
      final _Caller c = _Caller()..actionError = const cx.ConvexException('stack trace here', data: 'busy');
      await expectLater(
        _client(c).defineExercise(userExerciseId: 'ux:1', words: 'w'),
        throwsA(isA<ConvexCallException>().having((ConvexCallException e) => e.message, 'message', 'busy')),
      );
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

    test('define waits for the link, and fails when it does not come', () async {
      final FakeConvexClient fake = FakeConvexClient()..defineResult = sampleProposal;
      final ExerciseStore down = ExerciseStore(client: fake, isConnected: () => false, waitConnected: () async => false);
      await expectLater(down.define(flatAbs(), 'words'), throwsA(isA<ConvexCallException>()));
      expect(fake.calls.where((String x) => x.startsWith('defineExercise')), isEmpty);
      final ExerciseStore later = ExerciseStore(client: fake, isConnected: () => false, waitConnected: () async => true);
      final ExerciseProposal p = await later.define(flatAbs(), 'words', fileIds: <String>['f']);
      expect(p.candidates, hasLength(2));
      expect(fake.calls.last, 'defineExercise:ux:flat abs:words:f');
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
