import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opengym/app/deps.dart';
import 'package:opengym/app/session_times_wiring.dart';
import 'package:opengym/data/tracker_prefs.dart';
import 'package:opengym/data/tracker_source.dart';
import 'package:opengym/data/tracker_writer.dart';
import 'package:opengym/models.dart';
import 'package:opengym/screens/chat_screen.dart';

import 'support/fake_convex_client.dart';
import 'support/test_deps.dart';

/// ADR-053: the coach drafts new start and end times for a finished session; the session changes only when the person approves.
int _ms(int day, int h, int m) => DateTime(2026, 12, day, h, m).millisecondsSinceEpoch;

Session _forgotten() => Session(
      id: 's1',
      kind: 'gym',
      type: 'Gym',
      focus: 'Legs',
      startedAt: _ms(7, 16, 47),
      endedAt: _ms(8, 7, 46),
      exercises: <Exercise>[
        Exercise(id: 'e1', name: 'Hip clamp', sets: <SetEntry>[SetEntry(reps: 12, kg: 20, done: true, at: _ms(7, 18, 6))]),
        Exercise(id: 'e2', name: 'Flat Abs', sets: <SetEntry>[SetEntry(reps: 15, kg: 0, done: true, at: _ms(7, 18, 14))]),
      ],
    );

SessionTimesDraft _draft({String state = 'open'}) => SessionTimesDraft(
      sessionId: 's1',
      title: 'Gym Legs',
      startedAt: _ms(7, 16, 47),
      endedAt: _ms(7, 18, 20),
      state: state,
      changes: const <ExerciseDraftChange>[
        ExerciseDraftChange(label: 'Start', from: '16:47', to: '16:47'),
        ExerciseDraftChange(label: 'End', from: '07:46 (8 Dec)', to: '18:20'),
        ExerciseDraftChange(label: 'Duration', from: '899 min', to: '93 min'),
        ExerciseDraftChange(label: 'Why', to: 'The last set was at 18:14.'),
      ],
    );

class _Rig {
  _Rig(this.fake, this.d, this.source, this.writer);
  final FakeConvexClient fake;
  final AppDeps d;
  final FakeTrackerSource source;
  final TrackerWriter writer;
  String get thread => fake.serverThreads.keys.single;
}

/// The chat is open, the person said he forgot to finish, and the card is drafted. The session is written to Health already (version 1).
Future<_Rig> _rig({bool writeOn = true, bool written = true}) async {
  final FakeConvexClient fake = FakeConvexClient();
  final FakeTrackerSource source = FakeTrackerSource();
  final AppDeps d = await testDeps(fake, sessions: <Session>[_forgotten()], tracker: source);
  final TrackerSettings settings = TrackerSettings(InMemoryTrackerPrefs(TrackerPrefsState(
    writeOn: writeOn,
    writtenIds: written ? <String>{'s1'} : <String>{},
  )));
  await settings.load();
  final TrackerWriter writer = TrackerWriter(source: source, settings: settings);
  wireSessionTimes(store: d.store, coach: d.coach, writer: writer);
  d.coach.start();
  await d.coach.openPart(context: const ChatContext(screen: 'chat'), line: 'Chat', hint: '', composerHint: '');
  await d.coach.send('I forgot to click the end button');
  await pumpEventQueue();
  final _Rig r = _Rig(fake, d, source, writer);
  fake.sessionTimesDrafted(r.thread, 'Here are the times.', _draft());
  await pumpEventQueue();
  return r;
}

void main() {
  testWidgets('the card shows Start, End, Duration and Why, old to new, with Approve', (WidgetTester t) async {
    final _Rig r = (await t.runAsync(_rig))!;
    t.view.physicalSize = const Size(390, 3200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: ChatScreen(deps: r.d)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('Session times'), findsOneWidget);
    expect(find.text('Gym Legs'), findsOneWidget);
    expect(find.text('16:47 → 16:47'), findsOneWidget);
    expect(find.text('07:46 (8 Dec) → 18:20'), findsOneWidget);
    expect(find.text('899 min → 93 min'), findsOneWidget);
    expect(find.text('The last set was at 18:14.'), findsOneWidget);
    expect(find.text('Approve'), findsOneWidget);
    await t.tap(find.text('Approve'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(r.fake.sentAnswers.where((ChatAnswer? a) => a?.id == 'approve'), hasLength(1));
  });

  test('approval puts the new times on the phone, queues no outbox write, and writes Health again once with version 2', () async {
    final _Rig r = await _rig();
    r.fake.sessionTimesApplied(r.thread);
    await pumpEventQueue(times: 50);
    final Session s = r.d.store.sessionById('s1')!;
    expect(s.startedAt, _ms(7, 16, 47));
    expect(s.endedAt, _ms(7, 18, 20));
    expect(r.fake.calls.where((String c) => c.startsWith('saveSession')), isEmpty); // the server wrote the times; no second write
    expect(r.source.written.map((WorkoutWrite w) => (w.sessionId, w.version, w.end)), <(String?, int, DateTime)>[('s1', 2, DateTime.fromMillisecondsSinceEpoch(_ms(7, 18, 20)))]);
    expect(r.writer.settings.state.writtenWorkouts['s1']!.version, 2);
    // The same applied card read again changes nothing.
    r.fake.sessionTimesApplied(r.thread);
    await pumpEventQueue(times: 50);
    expect(r.source.written, hasLength(1));
  });

  test('the server copy arriving first does not stop the rewrite, and the rewrite is not repeated', () async {
    final _Rig r = await _rig();
    r.d.store.applySessionTimes('s1', _ms(7, 16, 47), _ms(7, 18, 20)); // the live subscription brought the new times first
    r.fake.sessionTimesApplied(r.thread);
    await pumpEventQueue(times: 50);
    expect(r.source.written.map((WorkoutWrite w) => w.version), <int>[2]);
  });

  test('the writer switch off: the times change, nothing is written', () async {
    final _Rig r = await _rig(writeOn: false);
    r.fake.sessionTimesApplied(r.thread);
    await pumpEventQueue(times: 50);
    expect(r.d.store.sessionById('s1')!.endedAt, _ms(7, 18, 20));
    expect(r.source.written, isEmpty);
  });

  test('a session that was never written to Health is written once, as version 1', () async {
    final _Rig r = await _rig(written: false);
    r.fake.sessionTimesApplied(r.thread);
    await pumpEventQueue(times: 50);
    expect(r.source.written.map((WorkoutWrite w) => w.version), <int>[1]);
  });

  test('the Edit screen path: a changed end writes again with the next version; an unchanged time does not', () async {
    final _Rig r = await _rig();
    final Session edited = _forgotten()..endedAt = _ms(7, 18, 30);
    r.d.store.updateSession(edited);
    await pumpEventQueue(times: 50);
    expect(r.source.written.map((WorkoutWrite w) => w.version), <int>[2]);
    final Session same = _forgotten()
      ..endedAt = _ms(7, 18, 30)
      ..note = 'felt good';
    r.d.store.updateSession(same);
    await pumpEventQueue(times: 50);
    expect(r.source.written, hasLength(1));
    final Session again = _forgotten()..endedAt = _ms(7, 18, 40);
    r.d.store.updateSession(again);
    await pumpEventQueue(times: 50);
    expect(r.source.written.map((WorkoutWrite w) => w.version), <int>[2, 3]);
    expect(r.source.written.every((WorkoutWrite w) => w.sessionId == 's1'), isTrue);
  });

  test('iPhone: a store that cannot replace is left as it is', () async {
    final _Rig r = await _rig();
    r.source.canReplace = false;
    r.fake.sessionTimesApplied(r.thread);
    await pumpEventQueue(times: 50);
    expect(r.d.store.sessionById('s1')!.endedAt, _ms(7, 18, 20));
    expect(r.source.written, isEmpty);
    expect(await r.writer.onSessionTimesChanged(r.d.store.sessionById('s1')!), WriteOutcome.cannotReplace);
  });

  test('the version and the times survive a restart of the prefs', () {
    const WrittenWorkout w = WrittenWorkout(version: 3, startMs: 10, endMs: 20);
    final WrittenWorkout? back = WrittenWorkout.decode(w.encoded);
    expect((back!.version, back.startMs, back.endMs), (3, 10, 20));
    expect(WrittenWorkout.decode('x|1'), isNull);
  });
}
