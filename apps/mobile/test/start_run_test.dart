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
  test('the subscription never answers, the poll returns ready: the proposal', () async {
    final FakeConvexClient fake = FakeConvexClient();
    final StartRun run = StartRun(client: fake, name: 'Gym', budget: const Duration(seconds: 5), pollEvery: _tick);
    await _wait(3);
    expect(fake.startReads, isNotEmpty); // pending: nothing yet
    var done = false;
    run.result.then((_) => done = true);
    await _wait(2);
    expect(done, isFalse);
    fake.readStartOverride = (String id) => StartRequest(requestId: id, status: 'ready', proposal: _legs);
    final StartProposal? p = await run.result.timeout(const Duration(seconds: 2));
    expect(p?.focus, 'Legs');
    final int reads = fake.startReads.length;
    await _wait(4);
    expect(fake.startReads.length, reads); // polling stopped
  });

  test('a failed answer from the poll ends the run with null', () async {
    final FakeConvexClient fake = FakeConvexClient();
    fake.readStartOverride = (String id) => StartRequest(requestId: id, status: 'failed');
    final StartRun run = StartRun(client: fake, name: 'Gym', budget: const Duration(seconds: 5), pollEvery: _tick);
    expect(await run.result.timeout(const Duration(seconds: 2)), isNull);
  });

  test('poll errors are ignored and a later poll succeeds', () async {
    final FakeConvexClient fake = FakeConvexClient();
    fake.readStartError = const ConvexCallException('offline');
    final StartRun run = StartRun(client: fake, name: 'Gym', budget: const Duration(seconds: 5), pollEvery: _tick);
    await _wait(5);
    expect(fake.startReads.length, greaterThan(1));
    fake.readStartError = null;
    fake.readStartOverride = (String id) => StartRequest(requestId: id, status: 'ready', proposal: _legs);
    expect((await run.result.timeout(const Duration(seconds: 2)))?.focus, 'Legs');
  });

  test('cancel stops the polling', () async {
    final FakeConvexClient fake = FakeConvexClient();
    final StartRun run = StartRun(client: fake, name: 'Gym', budget: const Duration(seconds: 5), pollEvery: _tick);
    await _wait(3);
    run.cancel();
    final int reads = fake.startReads.length;
    await _wait(5);
    expect(fake.startReads.length, reads);
  });

  test('after the budget ran out the poll still completes late', () async {
    final FakeConvexClient fake = FakeConvexClient();
    final StartRun run = StartRun(client: fake, name: 'Gym', budget: _tick * 2, pollEvery: _tick);
    expect(await run.result.timeout(const Duration(seconds: 2)), isNull);
    expect(run.gaveUp, isTrue);
    fake.readStartOverride = (String id) => StartRequest(requestId: id, status: 'ready', proposal: _legs);
    expect((await run.late.timeout(const Duration(seconds: 2))).focus, 'Legs');
  });
}
