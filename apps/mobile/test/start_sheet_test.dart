import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opengym/widgets/composer_bar.dart';
import 'package:opengym/app/deps.dart';
import 'package:opengym/data/convex_client.dart';
import 'package:opengym/stores/connection_store.dart';
import 'package:opengym/activity_log.dart';
import 'package:opengym/models.dart';
import 'package:opengym/screens/activity_log_form.dart';
import 'package:opengym/screens/session_screen.dart';
import 'package:opengym/widgets/og_button.dart';
import 'package:opengym/data/screen_awake.dart';
import 'support/fake_convex_client.dart';
import 'support/fake_timer_cues.dart';
import 'support/sheet_fixtures.dart';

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

void main() {
  // The fixture log: Home 2, Cycling 2 (Home is newer), Gym, Run, Bouldering.
  const List<String> order = <String>['Home', 'Cycling', 'Gym', 'Run', 'Bouldering'];

  test('startTypes lists both kinds, merged by key, most used first', () {
    final List<StartType> t = startTypes(<Session>[
      ...sheetLog,
      actSession('cycling ', 1, minutes: 10),
    ]);
    expect(t.map((StartType x) => x.name).toList(), <String>['cycling', 'Home', 'Gym', 'Run', 'Bouldering']); // the latest spelling
    expect(t.map((StartType x) => x.hasSets).toList(), <bool>[false, true, true, false, false]);
    expect(startTypes(<Session>[]), isEmpty);
  });

  testWidgets('step 1 lists the types of the log in order, the first highlighted, then Other',
      (WidgetTester t) async {
    t.view.physicalSize = const Size(800, 2000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await openHome(t);
    await openStart(t);
    expect(inSheet(find.text('Start session')), findsOneWidget);
    double? last;
    for (final String n in order) {
      expect(inSheet(find.text(n)), findsOneWidget, reason: n);
      final double y = t.getTopLeft(inSheet(find.text(n))).dy;
      if (last != null) {
        expect(y, greaterThan(last), reason: n);
      }
      last = y;
    }
    expect(t.getTopLeft(find.text('Other')).dy, greaterThan(last!));
    OgVariant variant(String n) =>
        t.widget<OgButton>(find.ancestor(of: inSheet(find.text(n)), matching: find.byType(OgButton))).variant;
    expect(variant('Home'), OgVariant.accent);
    expect(variant('Gym'), OgVariant.plain);
    // no coach pick, no focus, no reason, no Today card, no "New kind" row
    expect(find.text('Today'), findsNothing);
    expect(find.textContaining(' · '), findsNothing);
    expect(find.text('New kind of session'), findsNothing);
    expect(find.text('Start empty, without a plan ›'), findsOneWidget);
  });

  testWidgets('an empty log shows only Other, a short line and the empty link', (WidgetTester t) async {
    await openHome(t, sessions: <Session>[]);
    await openStart(t);
    expect(find.text('Nothing in your log yet.'), findsOneWidget);
    expect(find.text('Other'), findsOneWidget);
    expect(find.text('Start empty, without a plan ›'), findsOneWidget);
  });

  testWidgets('a type with sets opens step 2; the back arrow returns to step 1', (WidgetTester t) async {
    await openHome(t);
    await openStart(t);
    await pickType(t, 'Gym');
    expect(find.text('Gym'), findsOneWidget); // the title
    expect(find.text('Anything for today? (optional)'), findsOneWidget);
    expect(find.widgetWithText(TextField, noteHint), findsOneWidget);
    expect(find.text('Start'), findsOneWidget);
    expect(inSheet(find.text('Home')), findsNothing);
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(inSheet(find.text('Home')), findsOneWidget);
    expect(find.text('Anything for today? (optional)'), findsNothing);
  });

  testWidgets('step 2 writes the note in the shared composer: text, voice, camera, "+", and the Start button', (WidgetTester t) async {
    await openHome(t);
    await openStart(t);
    await pickType(t, 'Gym');
    expect(find.byType(ComposerBar), findsOneWidget);
    for (final String k in <String>['composer-plus', 'composer-camera', 'composer-mic']) {
      expect(find.byKey(ValueKey<String>(k)), findsOneWidget, reason: k);
    }
    expect(find.byKey(const ValueKey<String>('composer-send')), findsNothing); // "Start" is the action
    expect(inSheet(find.text('Start')), findsOneWidget);
  });

  testWidgets('the note is limited to 2000', (WidgetTester t) async {
    await openHome(t);
    await openStart(t);
    await pickType(t, 'Gym');
    await t.enterText(find.widgetWithText(TextField, noteHint), 'w' * 2300);
    await t.pump();
    expect(t.widget<TextField>(find.widgetWithText(TextField, 'w' * 2000)).controller!.text.length, 2000);
  });

  testWidgets('Start sends the fixed name and the note, shows Preparing, opens the proposal',
      (WidgetTester t) async {
    final (FakeConvexClient fake, AppDeps d) = await openHome(t);
    await openStart(t);
    await pickAndStart(t, 'Gym', note: '  left hand is sore ');
    expect(find.textContaining('Preparing'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('loader-line')), findsOneWidget);
    expect(find.text('Start empty now'), findsOneWidget);
    expect(fake.startNames.single, 'Gym');
    expect(fake.startSent.single.$2, 'left hand is sore');
    expect(fake.calls.where((String c) => c.startsWith('saveSession')), isEmpty);
    fake.answerStart(StartRequest(requestId: fake.lastStartId, status: 'ready', proposal: _legs));
    await t.pumpAndSettle();
    expect(find.byType(SessionScreen), findsOneWidget);
    expect(d.store.active!.focus, 'Legs');
    expect(d.store.active!.exercises.single.name, 'Squat');
    expect(d.store.active!.planNote, 'Legs are due');
    expect(d.store.active!.dayNote, 'left hand is sore');
    expect(find.text('Legs are due'), findsNothing); // the rationale is one tap away
    await t.tap(find.byKey(const ValueKey<String>('why-icon')));
    await t.pumpAndSettle();
    expect(find.text('Legs are due'), findsOneWidget);
  });

  testWidgets('without a note the request carries no text', (WidgetTester t) async {
    final (FakeConvexClient fake, AppDeps _) = await openHome(t);
    await openStart(t);
    await pickAndStart(t, 'Home');
    expect(fake.startNames.single, 'Home');
    expect(fake.startSent.single.$2, isNull);
  });

  testWidgets('keyboard-safe: the Start button stays above the keyboard', (WidgetTester t) async {
    t.view.physicalSize = const Size(390 * 3, 844 * 3);
    t.view.devicePixelRatio = 3;
    t.view.viewInsets = const FakeViewPadding(bottom: 300 * 3);
    addTearDown(t.view.reset);
    await openHome(t);
    await openStart(t);
    await pickType(t, 'Home');
    expect(t.getRect(inSheet(find.text('Start'))).bottom, lessThanOrEqualTo(844 - 300));
    expect(t.takeException(), isNull);
  });

  Finder tryAgain() => find.byKey(const ValueKey<String>('coach-try-again'));
  Finder startEmpty() => find.byKey(const ValueKey<String>('coach-start-empty'));

  testWidgets('failed request: no session is made; Try again and Start an empty session are offered (ADR-046)',
      (WidgetTester t) async {
    final (FakeConvexClient fake, AppDeps d) = await openHome(t);
    await openStart(t);
    await pickAndStart(t, 'Home', note: 'knee');
    fake.answerStart(StartRequest(requestId: fake.lastStartId, status: 'failed'));
    await t.pumpAndSettle();
    expect(find.text('The coach did not answer. No session was made.'), findsOneWidget);
    expect(tryAgain(), findsOneWidget);
    expect(startEmpty(), findsOneWidget);
    expect(d.store.active, isNull);
    expect(find.byType(SessionScreen), findsNothing);
  });

  testWidgets('Try again sends the same activity and note again', (WidgetTester t) async {
    final (FakeConvexClient fake, AppDeps d) = await openHome(t);
    await openStart(t);
    await pickAndStart(t, 'Home', note: 'knee');
    fake.answerStart(StartRequest(requestId: fake.lastStartId, status: 'failed'));
    await t.pumpAndSettle();
    await t.tap(tryAgain());
    await t.pump();
    expect(fake.startNames, <String?>['Home', 'Home']);
    expect(fake.startSent.map((r) => r.$2).toList(), <String?>['knee', 'knee']);
    fake.answerStart(StartRequest(requestId: fake.lastStartId, status: 'ready', proposal: _legs));
    await t.pumpAndSettle();
    expect(d.store.active!.exercises.single.name, 'Squat');
  });

  testWidgets('Start an empty session after a failure opens an empty one with the note kept', (WidgetTester t) async {
    final (FakeConvexClient fake, AppDeps d) = await openHome(t);
    await openStart(t);
    await pickAndStart(t, 'Home', note: 'knee');
    fake.answerStart(StartRequest(requestId: fake.lastStartId, status: 'failed'));
    await t.pumpAndSettle();
    await t.tap(startEmpty());
    await t.pumpAndSettle();
    expect(d.store.active!.type, 'Home');
    expect(d.store.active!.exercises, isEmpty);
    expect(d.store.active!.dayNote, 'knee');
  });

  testWidgets('the app waits for the 120 s of the server: still waiting at 100 s, failed message at 130 s',
      (WidgetTester t) async {
    final (FakeConvexClient _, AppDeps d) = await openHome(t);
    await openStart(t);
    await pickAndStart(t, 'Home');
    await t.pump(const Duration(seconds: 100));
    expect(find.text('This takes longer than expected. Still working.'), findsOneWidget);
    expect(d.store.active, isNull);
    await t.pump(const Duration(seconds: 31));
    await t.pumpAndSettle();
    expect(find.text('The coach did not answer. No session was made.'), findsOneWidget);
    expect(d.store.active, isNull);
  });

  testWidgets('request error: the failure message, no session', (WidgetTester t) async {
    final (FakeConvexClient fake, AppDeps d) = await openHome(t);
    fake.failNext = const ConvexCallException('nope');
    await openStart(t);
    await pickAndStart(t, 'Gym');
    await t.pumpAndSettle();
    expect(find.text('The coach did not answer. No session was made.'), findsOneWidget);
    expect(d.store.active, isNull);
  });

  group('screen awake', () {
    testWidgets('held while the loader shows, released on failure', (WidgetTester t) async {
      final FakeScreenAwake awake = FakeScreenAwake();
      final (FakeConvexClient fake, AppDeps _) = await openHome(t, awake: awake);
      await openStart(t);
      expect(awake.on, isFalse);
      await pickAndStart(t, 'Gym');
      expect(find.textContaining('Preparing'), findsOneWidget);
      expect(awake.on, isTrue);
      fake.answerStart(StartRequest(requestId: fake.lastStartId, status: 'failed'));
      await t.pumpAndSettle();
      expect(find.text('The coach did not answer. No session was made.'), findsOneWidget);
      expect(awake.on, isFalse);
    });

    testWidgets('released when "Start empty now" is pressed', (WidgetTester t) async {
      final FakeScreenAwake awake = FakeScreenAwake();
      await openHome(t, awake: awake);
      await openStart(t);
      await pickAndStart(t, 'Gym');
      expect(awake.on, isTrue);
      await t.tap(find.text('Start empty now'));
      await t.pumpAndSettle();
      expect(awake.on, isFalse);
    });

    test('one lease cannot turn off the hold of another', () async {
      final FakeScreenAwake inner = FakeScreenAwake();
      final ScreenAwakeHub hub = ScreenAwakeHub(inner);
      final ScreenAwake a = hub.lease();
      final ScreenAwake b = hub.lease();
      await a.enable();
      await b.enable();
      await b.disable();
      expect(inner.on, isTrue);
      await a.disable();
      expect(inner.on, isFalse);
      expect(inner.calls, <String>['enable', 'disable']);
    });
  });

  group('link not up when Start is pressed', () {
    testWidgets('the loader shows at once; the request goes out when the link comes up', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps d) = await openHome(t, connected: false);
      d.connection.state = ConnState.connecting;
      await openStart(t);
      await pickAndStart(t, 'Gym');
      await t.pump(const Duration(seconds: 3));
      expect(find.text('Preparing "Gym"'), findsOneWidget);
      expect(fake.startSent, isEmpty);
      d.connection.state = ConnState.connected;
      // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
      d.connection.notifyListeners();
      await t.pump();
      expect(fake.startSent, hasLength(1));
      expect(find.text('You are offline. No session was made.'), findsNothing);
      fake.answerStart(StartRequest(requestId: fake.lastStartId, status: 'ready', proposal: _legs));
      await t.pumpAndSettle();
      expect(find.byType(SessionScreen), findsOneWidget);
    });

    testWidgets('a link still down after the wait fails with the offline choices', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps d) = await openHome(t, connected: false);
      d.connection.state = ConnState.offline;
      await openStart(t);
      await pickAndStart(t, 'Gym');
      await t.pump(const Duration(seconds: 19));
      expect(find.text('Preparing "Gym"'), findsOneWidget);
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
      expect(fake.startSent, isEmpty);
      expect(find.text('You are offline. No session was made.'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      expect(startEmpty(), findsOneWidget);
    });

    testWidgets('not configured fails at once, with no wait', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps d) = await openHome(t, connected: false);
      d.connection.state = ConnState.notConfigured;
      await openStart(t);
      await pickAndStart(t, 'Gym');
      await t.pump();
      await t.pump();
      expect(fake.startSent, isEmpty);
      expect(find.text('You are offline. No session was made.'), findsOneWidget);
    });
  });

  testWidgets('offline: no request; the plain message offers an empty session', (WidgetTester t) async {
    final (FakeConvexClient fake, AppDeps d) = await openHome(t, connected: false);
    await openStart(t);
    await pickAndStart(t, 'Home', note: 'quick');
    await t.pump(const Duration(seconds: 21)); // the link wait ends
    await t.pumpAndSettle();
    expect(fake.startSent, isEmpty);
    expect(find.text('You are offline. No session was made.'), findsOneWidget);
    expect(d.store.active, isNull);
    await t.tap(startEmpty());
    await t.pumpAndSettle();
    expect(d.store.active!.type, 'Home');
    expect(d.store.active!.exercises, isEmpty);
    expect(d.outbox.length, 0);
  });

  testWidgets('Start empty now skips the wait; a late answer opens nothing', (WidgetTester t) async {
    final (FakeConvexClient fake, AppDeps d) = await openHome(t);
    await openStart(t);
    await pickAndStart(t, 'Gym');
    await t.tap(find.text('Start empty now'));
    await t.pumpAndSettle();
    expect(d.store.active!.type, 'Gym');
    expect(d.store.active!.exercises, isEmpty);
    fake.answerStart(StartRequest(
        requestId: fake.lastStartId, status: 'ready', proposal: const StartProposal(kind: 'gym', type: 'Late')));
    await t.pumpAndSettle();
    expect(d.store.active!.type, isNot('Late'));
  });

  testWidgets('Start empty, without a plan: an empty Gym session', (WidgetTester t) async {
    final (FakeConvexClient _, AppDeps d) = await openHome(t);
    await openStart(t);
    await t.tap(find.text('Start empty, without a plan ›'));
    await t.pumpAndSettle();
    expect(d.store.active!.type, 'Gym');
    expect(d.store.active!.exercises, isEmpty);
  });

  testWidgets('a time/distance type goes to step 2 with Start, never to the Log form', (WidgetTester t) async {
    t.view.physicalSize = const Size(800, 2000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final (FakeConvexClient fake, AppDeps d) = await openHome(t);
    await openStart(t);
    await pickType(t, 'Run');
    expect(find.byType(ActivityLogForm), findsNothing);
    expect(find.text('Start'), findsOneWidget);
    expect(find.text('What did you do?'), findsNothing);
    expect(fake.startSent, isEmpty);
    expect(d.store.active, isNull);
  });

  group('Other', () {
    const String hint = 'quick home session, 15 min';
    Finder field() => find.widgetWithText(TextField, hint);
    Finder start() => find.ancestor(of: find.text('Start'), matching: find.byType(OgButton));

    testWidgets('one text field and Start; no name and no shape buttons; Start waits for text',
        (WidgetTester t) async {
      await openHome(t);
      await openStart(t);
      await openOther(t);
      expect(find.text('What do you want to do?'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Sets and reps'), findsNothing);
      expect(find.text('Time or distance'), findsNothing);
      expect(find.text('Name'), findsNothing);
      expect(t.widget<OgButton>(start()).onPressed, isNull);
      await t.enterText(field(), '   ');
      await t.pump();
      expect(t.widget<OgButton>(start()).onPressed, isNull);
      await t.enterText(field(), 'y' * 2300);
      await t.pump();
      expect(t.widget<OgButton>(start()).onPressed, isNotNull);
      expect(t.widget<TextField>(find.widgetWithText(TextField, 'y' * 2000)).controller!.text.length, 2000);
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(inSheet(find.text('Home')), findsOneWidget);
    });

    testWidgets('Start sends the text and no name, shows Preparing, opens the proposal', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps d) = await openHome(t);
      await openStart(t);
      await openOther(t);
      await t.enterText(field(), '  i want a quick home session ');
      await t.pump();
      await t.tap(find.text('Start'));
      await t.pump();
      expect(find.textContaining('Preparing'), findsOneWidget);
      expect(fake.startNames.single, isNull);
      expect(fake.startSent.single.$2, 'i want a quick home session');
      fake.answerStart(StartRequest(requestId: fake.lastStartId, status: 'ready', proposal: _legs));
      await t.pumpAndSettle();
      expect(find.byType(SessionScreen), findsOneWidget);
      expect(d.store.active!.exercises.single.name, 'Squat');
      expect(find.byType(ActivityLogForm), findsNothing);
    });

    testWidgets('offline: no request, the plain message; an empty session is named from the text before the first comma',
        (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps d) = await openHome(t, connected: false);
      await openStart(t);
      await openOther(t);
      await t.enterText(field(), 'hotel gym, 30 min');
      await t.pump();
      await t.tap(find.text('Start'));
      await t.pump(const Duration(seconds: 21)); // the link wait ends
      await t.pumpAndSettle();
      expect(fake.startSent, isEmpty);
      expect(d.store.active, isNull);
      await t.tap(startEmpty());
      await t.pumpAndSettle();
      expect(d.store.active!.type, 'Hotel gym');
      expect(d.store.active!.exercises, isEmpty);
    });

    testWidgets('a failed request then Start an empty session: named from the text', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps d) = await openHome(t);
      await openStart(t);
      await openOther(t);
      await t.enterText(field(), 'wing sup, easy');
      await t.pump();
      await t.tap(find.text('Start'));
      await t.pump();
      fake.answerStart(StartRequest(requestId: fake.lastStartId, status: 'failed'));
      await t.pumpAndSettle();
      await t.tap(startEmpty());
      await t.pumpAndSettle();
      expect(d.store.active!.type, 'Wing sup');
      expect(d.store.active!.exercises, isEmpty);
    });
  });
}
