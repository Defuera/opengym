import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opengym/data/hint_prefs.dart';
import 'package:opengym/models.dart';
import 'package:opengym/screens/session_screen.dart';
import 'package:opengym/store.dart';
import 'package:opengym/stores/hint_store.dart';
import 'package:opengym/theme.dart';
import 'package:opengym/widgets/set_editor_card.dart';

import 'support/fake_convex_client.dart';
import 'support/test_deps.dart';

const Key _close = ValueKey<String>('hint-close');
Finder get _tip => find.textContaining('Tip: press and hold');
Finder get _kgPlus => find.widgetWithIcon(StepperButton, Icons.add).at(1);

DateTime _clock = DateTime(2026, 12, 2, 10);

Future<HintStore> _open(WidgetTester t, {bool time = false}) async {
  _clock = DateTime(2026, 12, 2, 10);
  t.view.physicalSize = const Size(390 * 2, 844 * 2);
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  final HintStore hints = HintStore(InMemoryHintRepository(), now: () => _clock);
  final deps = await testDeps(FakeConvexClient(), hints: hints);
  deps.store.begin(activity: 'Gym', prepared: <Exercise>[
    Exercise(id: 'a', name: 'Curl', fresh: false, sets: <SetEntry>[SetEntry(reps: 8, kg: 10)]),
    Exercise(id: 'b', name: 'Press', fresh: false, sets: <SetEntry>[SetEntry(reps: 8, kg: 10)]),
    Exercise(id: 'c', name: 'Bike', measure: measureTime, fresh: false, sets: <SetEntry>[SetEntry.time(10)]),
  ]);
  if (time) {
    deps.store.pickExercise(2);
  }
  await t.pumpWidget(MaterialApp(
    theme: ThemeData(scaffoldBackgroundColor: OG.ground),
    home: SessionScreen(store: deps.store, deps: deps),
  ));
  await t.pump();
  return hints;
}

Future<void> _taps(WidgetTester t, Finder f, int n, Duration gap) async {
  for (int i = 0; i < n; i++) {
    await t.tap(f);
    _clock = _clock.add(gap);
    await t.pump(gap);
  }
}

void main() {
  const Duration quick = Duration(milliseconds: 200);

  testWidgets('five quick taps on kg plus show the card', (WidgetTester t) async {
    await _open(t);
    await _taps(t, _kgPlus, 5, quick);
    expect(_tip, findsOneWidget);
  });

  testWidgets('four taps do not', (WidgetTester t) async {
    await _open(t);
    await _taps(t, _kgPlus, 4, quick);
    expect(_tip, findsNothing);
  });

  testWidgets('slow taps do not', (WidgetTester t) async {
    await _open(t);
    await _taps(t, _kgPlus, 5, const Duration(seconds: 2));
    expect(_tip, findsNothing);
  });

  testWidgets('a hold marks learned and hides the card', (WidgetTester t) async {
    final HintStore h = await _open(t);
    await _taps(t, _kgPlus, 5, quick);
    expect(_tip, findsOneWidget);
    final TestGesture g = await t.startGesture(t.getCenter(_kgPlus));
    await t.pump(const Duration(milliseconds: 700));
    await g.up();
    await t.pump();
    expect(_tip, findsNothing);
    expect(h.stateOf(holdToStep10).learned, isTrue);
  });

  testWidgets('close hides it for good', (WidgetTester t) async {
    final HintStore h = await _open(t);
    await _taps(t, _kgPlus, 5, quick);
    await t.tap(find.byKey(_close));
    await t.pump();
    expect(_tip, findsNothing);
    expect(h.stateOf(holdToStep10).dismissed, isTrue);
    await _taps(t, _kgPlus, 5, quick);
    expect(_tip, findsNothing);
  });

  testWidgets('leaving the exercise hides it without a dismissal', (WidgetTester t) async {
    final HintStore h = await _open(t);
    await _taps(t, _kgPlus, 5, quick);
    expect(_tip, findsOneWidget);
    final AppStore store = (t.widget(find.byType(SessionScreen)) as SessionScreen).store;
    store.pickExercise(1);
    await t.pump(const Duration(seconds: 1));
    expect(_tip, findsNothing);
    expect(h.stateOf(holdToStep10).dismissed, isFalse);
    expect(h.stateOf(holdToStep10).shown, 1);
  });

  testWidgets('minutes: five quick taps show the minutes hint', (WidgetTester t) async {
    await _open(t, time: true);
    final Finder plus = find.widgetWithIcon(StepperButton, Icons.add);
    await _taps(t, plus, 5, quick);
    expect(find.textContaining('5 minutes'), findsOneWidget);
  });
}
