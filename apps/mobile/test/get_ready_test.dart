import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opengym/data/in_memory_session_repository.dart';
import 'package:opengym/models.dart';
import 'package:opengym/screens/session_screen.dart';
import 'package:opengym/store.dart';
import 'package:opengym/stores/countdown_store.dart';
import 'package:opengym/theme.dart';

import 'support/fake_countdown_signal.dart';
import 'support/fake_timer_cues.dart';

class _Clock {
  DateTime t = DateTime(2026, 12, 1, 10);
  DateTime call() => t;
  void add(Duration d) => t = t.add(d);
}

ValueKey<String> _k(String s) => ValueKey<String>(s);

Exercise _hold(String id) => Exercise(
      id: id,
      name: 'Wall sit $id',
      measure: measureTime,
      fresh: false,
      sets: <SetEntry>[SetEntry.time(0.5), SetEntry.time(0.5)],
    );

void main() {
  late _Clock clock;
  late AppStore store;
  late FakeTimerCues cues;
  late FakeCountdownSignal sig;
  late List<String> haptics;

  setUp(() {
    haptics = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform,
        (MethodCall c) async {
      if (c.method == 'HapticFeedback.vibrate') {
        haptics.add(c.arguments as String);
      }
      return null;
    });
  });
  tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, null));

  Future<void> open(WidgetTester t) async {
    clock = _Clock();
    cues = FakeTimerCues();
    sig = FakeCountdownSignal();
    store = AppStore(InMemorySessionRepository(), countdown: CountdownStore(now: clock.call, cues: cues, signal: sig));
    await store.load();
    store.begin(prepared: <Exercise>[_hold('a'), _hold('b')]);
    await t.pumpWidget(MaterialApp(
      theme: ThemeData(scaffoldBackgroundColor: OG.ground),
      home: SessionScreen(store: store),
    ));
    await t.pump();
  }

  Future<void> pass(WidgetTester t, Duration d) async {
    clock.add(d);
    await t.pump(const Duration(milliseconds: 250));
  }

  String number(WidgetTester t) => t.widget<Text>(find.byKey(_k('get-ready-number'))).data!;

  testWidgets('the lead-in shows 3, 2, 1, then the timer runs from the full time', (WidgetTester t) async {
    await open(t);
    expect(getReadySeconds, 3);
    await t.tap(find.byKey(_k('countdown-start')));
    await t.pump();
    expect(find.text('Get ready'), findsOneWidget);
    expect(number(t), '3');
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.byKey(_k('countdown-time')), findsNothing);
    expect(sig.calls, isEmpty);
    expect(cues.calls, isEmpty);
    await pass(t, const Duration(seconds: 1));
    expect(number(t), '2');
    await pass(t, const Duration(seconds: 1));
    expect(number(t), '1');
    await pass(t, const Duration(seconds: 1));
    expect(find.byKey(_k('get-ready-number')), findsNothing);
    expect(t.widget<Text>(find.byKey(_k('countdown-time'))).data, '0:30');
    expect(cues.count('start'), 1);
    expect(sig.at, clock.t.add(const Duration(seconds: 30)));
    expect(haptics, contains('HapticFeedbackType.lightImpact'));
    expect(haptics.last, 'HapticFeedbackType.mediumImpact');
    await pass(t, const Duration(seconds: 30));
    final SetEntry s = store.active!.exercises.first.sets.first;
    expect(s.done, isTrue);
    expect(s.minutes, 0.5); // the recorded time has no lead-in seconds
  });

  testWidgets('Cancel in the lead-in returns to the idle card and records nothing', (WidgetTester t) async {
    await open(t);
    await t.tap(find.byKey(_k('countdown-start')));
    await t.pump();
    await pass(t, const Duration(seconds: 1));
    await t.tap(find.byKey(_k('get-ready-cancel')));
    await t.pump();
    expect(find.byKey(_k('countdown-start')), findsOneWidget);
    expect(find.byKey(_k('get-ready-number')), findsNothing);
    await pass(t, const Duration(seconds: 60));
    expect(store.countdown.active, isFalse);
    expect(store.active!.exercises.first.sets.any((SetEntry x) => x.done), isFalse);
    expect(cues.count('start'), 0);
    expect(sig.at, isNull);
  });

  testWidgets('another exercise or entry cancels the lead-in', (WidgetTester t) async {
    await open(t);
    await t.tap(find.byKey(_k('countdown-start')));
    await t.pump();
    store.pickExercise(1);
    await t.pump();
    expect(store.countdown.active, isFalse);
    await t.tap(find.byKey(_k('countdown-start')));
    await t.pump();
    store.pickSet(1);
    await t.pump();
    expect(store.countdown.active, isFalse);
    await pass(t, const Duration(seconds: 10));
    expect(cues.count('start'), 0);
  });

  testWidgets('background or leaving the screen cancels the lead-in', (WidgetTester t) async {
    await open(t);
    await t.tap(find.byKey(_k('countdown-start')));
    await t.pump();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump();
    expect(store.countdown.active, isFalse);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    await t.tap(find.byKey(_k('countdown-start')));
    await t.pump();
    await t.pumpWidget(const SizedBox.shrink());
    expect(store.countdown.active, isFalse);
    clock.add(const Duration(seconds: 10));
    store.countdown.tick();
    expect(cues.count('start'), 0);
  });

  test('a running timer is not cancelled by leaving the screen', () {
    final _Clock c = _Clock();
    final CountdownStore cd = CountdownStore(now: c.call, getReady: Duration.zero);
    final Object owner = Object();
    cd.setScreenVisible(owner, true);
    cd.start(Object(), 1, () {});
    cd.setScreenVisible(owner, false);
    expect(cd.active, isTrue);
    cd.dispose();
  });
}
