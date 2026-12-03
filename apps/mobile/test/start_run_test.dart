import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opengym/data/convex_client.dart';
import 'package:opengym/models.dart';
import 'package:opengym/stores/start_run.dart';
import 'support/fake_convex_client.dart';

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
      PlanExercise(name: 'Squat', sets: <PlanSet>[PlanSet(reps: 8, kg: 60)]),
    ],
  ),
);

const Duration _tick = Duration(milliseconds: 10);

Future<void> _wait(int ticks) => Future<void>.delayed(_tick * ticks);

void main() {
  test('the subscription never answers, the poll returns ready: the proposal',
      () async {
    final FakeConvexClient fake = FakeConvexClient();
    final StartRun run = StartRun(
        client: fake,
        name: 'Gym',
        budget: const Duration(seconds: 5),
        pollEvery: _tick);
    await _wait(3);
    expect(fake.startReads, isNotEmpty); // pending: nothing yet
    var done = false;
    run.result.then((_) => done = true);
    await _wait(2);
    expect(done, isFalse);
    fake.readStartOverride = (String id) =>
        StartRequest(requestId: id, status: 'ready', proposal: _legs);
    final StartProposal? p =
        await run.result.timeout(const Duration(seconds: 2));
    expect(p?.focus, 'Legs');
    final int reads = fake.startReads.length;
    await _wait(4);
    expect(fake.startReads.length, reads); // polling stopped
  });

  test('a failed answer from the poll ends the run with null', () async {
    final FakeConvexClient fake = FakeConvexClient();
    fake.readStartOverride =
        (String id) => StartRequest(requestId: id, status: 'failed');
    final StartRun run = StartRun(
        client: fake,
        name: 'Gym',
        budget: const Duration(seconds: 5),
        pollEvery: _tick);
    expect(await run.result.timeout(const Duration(seconds: 2)), isNull);
  });

  test('poll errors are ignored and a later poll succeeds', () async {
    final FakeConvexClient fake = FakeConvexClient();
    fake.readStartError = const ConvexCallException('offline');
    final StartRun run = StartRun(
        client: fake,
        name: 'Gym',
        budget: const Duration(seconds: 5),
        pollEvery: _tick);
    await _wait(5);
    expect(fake.startReads.length, greaterThan(1));
    fake.readStartError = null;
    fake.readStartOverride = (String id) =>
        StartRequest(requestId: id, status: 'ready', proposal: _legs);
    expect(
        (await run.result.timeout(const Duration(seconds: 2)))?.focus, 'Legs');
  });

  test('cancel stops the polling', () async {
    final FakeConvexClient fake = FakeConvexClient();
    final StartRun run = StartRun(
        client: fake,
        name: 'Gym',
        budget: const Duration(seconds: 5),
        pollEvery: _tick);
    await _wait(3);
    run.cancel();
    final int reads = fake.startReads.length;
    await _wait(5);
    expect(fake.startReads.length, reads);
  });

  test('after the budget ran out the poll still completes late', () async {
    final FakeConvexClient fake = FakeConvexClient();
    final StartRun run = StartRun(
        client: fake, name: 'Gym', budget: _tick * 2, pollEvery: _tick);
    expect(await run.result.timeout(const Duration(seconds: 2)), isNull);
    expect(run.gaveUp, isTrue);
    fake.readStartOverride = (String id) =>
        StartRequest(requestId: id, status: 'ready', proposal: _legs);
    expect((await run.late.timeout(const Duration(seconds: 2))).focus, 'Legs');
  });

  group('send over https (fake time)', () {
    const Duration poll = Duration(seconds: 3);
    StartRequest ready(String id) =>
        StartRequest(requestId: id, status: 'ready', proposal: _legs);

    StartRun make(FakeConvexClient f) => StartRun(
        client: f,
        name: 'Gym',
        budget: const Duration(seconds: 90),
        pollEvery: poll);

    test(
        'the websocket send never completes: sent over https, poll ready gives the proposal',
        () {
      fakeAsync((FakeAsync async) {
        final FakeConvexClient fake = FakeConvexClient()
          ..startSendGate = Completer<void>();
        final StartRun run = make(fake);
        StartProposal? got;
        run.result.then((StartProposal? p) => got = p);
        async.elapse(const Duration(seconds: 3));
        expect(fake.startHttpSent, isEmpty); // under 4 s
        async.elapse(
            const Duration(seconds: 3)); // 6 s: the next tick sends over https
        expect(fake.startHttpSent, <String>[run.requestId]);
        fake.readStartOverride = ready;
        async.elapse(poll);
        expect(got?.focus, 'Legs');
        run.cancel();
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('the live stream never emits, a poll returns ready: the proposal', () {
      fakeAsync((FakeAsync async) {
        final FakeConvexClient fake = FakeConvexClient();
        final StartRun run = make(fake);
        StartProposal? got;
        run.result.then((StartProposal? p) => got = p);
        async.elapse(poll * 2);
        expect(got, isNull);
        fake.readStartOverride = ready;
        async.elapse(poll);
        expect(got?.focus, 'Legs');
        expect(fake.startHttpSent, isEmpty); // the websocket send worked
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('both sends throw, a later https send works: the proposal', () {
      fakeAsync((FakeAsync async) {
        final FakeConvexClient fake = FakeConvexClient()
          ..startSendError = const ConvexCallException('offline')
          ..httpStartError = const ConvexCallException('offline');
        final StartRun run = make(fake);
        StartProposal? got;
        bool done = false;
        run.result.then((StartProposal? p) {
          got = p;
          done = true;
        });
        async.elapse(poll * 3);
        expect(fake.startHttpSent.length, greaterThan(1)); // retried each tick
        expect(done, isFalse); // a send error alone does not end the run
        fake.httpStartError = null;
        async.elapse(poll);
        final int sends = fake.startHttpSent.length;
        async.elapse(poll * 2);
        expect(fake.startHttpSent.length, sends); // sent: no more retries
        fake.readStartOverride = ready;
        async.elapse(poll);
        expect(got?.focus, 'Legs');
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('a poll that throws or hangs does not stop later polls', () {
      fakeAsync((FakeAsync async) {
        final FakeConvexClient fake = FakeConvexClient()
          ..readStartError = const ConvexCallException('t');
        final StartRun run = make(fake);
        async.elapse(poll * 3);
        final int reads = fake.startReads.length;
        expect(reads, greaterThanOrEqualTo(3));
        fake.readStartError = null;
        fake.readStartOverride = ready;
        StartProposal? got;
        run.result.then((StartProposal? p) => got = p);
        async.elapse(poll);
        expect(got?.focus, 'Legs');
      });
    });

    test('failed from a poll ends the run with null and no timers stay', () {
      fakeAsync((FakeAsync async) {
        final FakeConvexClient fake = FakeConvexClient()
          ..readStartOverride =
              (String id) => StartRequest(requestId: id, status: 'failed');
        final StartRun run = make(fake);
        bool done = false;
        StartProposal? got = _legs;
        run.result.then((StartProposal? p) {
          got = p;
          done = true;
        });
        async.elapse(poll);
        expect(done, isTrue);
        expect(got, isNull);
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('cancel stops every timer', () {
      fakeAsync((FakeAsync async) {
        final FakeConvexClient fake = FakeConvexClient()
          ..startSendGate = Completer<void>();
        final StartRun run = make(fake);
        async.elapse(poll);
        run.cancel();
        expect(async.pendingTimers, isEmpty);
        final int reads = fake.startReads.length;
        async.elapse(poll * 5);
        expect(fake.startReads.length, reads);
        expect(fake.startHttpSent, isEmpty);
      });
    });
  });
}
