// Visual proof of the countdown on the session screen. Not part of the normal
// suite (no _test suffix). Run by path:
//   flutter test test/shots/hint_shots.dart
// It writes hint.png (the session screen with the hint showing) at
// 390x844 logical px, pixel ratio 3.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opengym/models.dart';
import 'package:opengym/screens/session_screen.dart';
import 'package:opengym/widgets/set_editor_card.dart';
import 'package:opengym/data/hint_prefs.dart';
import 'package:opengym/stores/hint_store.dart';
import 'package:opengym/theme.dart';

import '../support/fake_convex_client.dart';
import '../support/load_fonts.dart';
import '../support/test_deps.dart';

const String _out = '/Users/admin/dw/tasks/drive-gym-days-development-858ja0cc/shots/hints';

Future<void> _save(WidgetTester t, GlobalKey key, String name) async {
  await t.runAsync(() async {
    final RenderRepaintBoundary b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final ui.Image img = await b.toImage(pixelRatio: 3);
    final ByteData? bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    await Directory(_out).create(recursive: true);
    await File('$_out/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(() async {
    if (await loadTestFonts()) {
      OG.fontFamily = 'TestRoboto';
    }
  });
  tearDownAll(() => OG.fontFamily = null);

  testWidgets('session screen with the hint', (WidgetTester t) async {
    t.view.physicalSize = const Size(390 * 3, 844 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final HintStore hints = HintStore(InMemoryHintRepository());
    final deps = await testDeps(FakeConvexClient(), hints: hints);
    deps.store.begin(activity: 'Gym', focus: 'Upper', prepared: <Exercise>[
      Exercise(
        id: 'a',
        name: 'Bench press',
        fresh: false,
        sets: <SetEntry>[SetEntry(reps: 8, kg: 40), SetEntry(reps: 8, kg: 40), SetEntry(reps: 8, kg: 40)],
      ),
    ]);
    final GlobalKey key = GlobalKey();
    await t.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(scaffoldBackgroundColor: OG.ground, fontFamily: 'TestRoboto'),
        home: SessionScreen(store: deps.store, deps: deps),
      ),
    ));
    await t.pump();
    final Finder plus = find.widgetWithIcon(StepperButton, Icons.add).at(1);
    for (int i = 0; i < 5; i++) {
      await t.tap(plus);
      await t.pump(const Duration(milliseconds: 200));
    }
    await t.pump();
    await _save(t, key, 'hint');
    await t.pumpWidget(const SizedBox.shrink());
  });
}
