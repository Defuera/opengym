// Visual proof of the 3-2-1 lead-in on the session screen. Not part of the normal
// suite (no _test suffix). Run by path:
//   flutter test test/shots/get_ready_shots.dart
// It writes get_ready_3.png and get_ready_1.png (the 3-2-1 lead-in) at
// 390x844 logical px, pixel ratio 3.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opengym/data/in_memory_session_repository.dart';
import 'package:opengym/models.dart';
import 'package:opengym/screens/session_screen.dart';
import 'package:opengym/store.dart';
import 'package:opengym/stores/countdown_store.dart';
import 'package:opengym/theme.dart';

import '../support/load_fonts.dart';

const String _out = '/Users/admin/dw/tasks/drive-gym-days-development-858ja0cc/shots/countdown';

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

  testWidgets('session screen in the get-ready lead-in', (WidgetTester t) async {
    t.view.physicalSize = const Size(390 * 3, 844 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    DateTime now = DateTime(2026, 12, 1, 10);
    final AppStore store = AppStore(InMemorySessionRepository(), countdown: CountdownStore(now: () => now));
    await store.load();
    store.begin(activity: 'Gym', focus: 'Legs', prepared: <Exercise>[
      Exercise(
        id: 'w',
        name: 'Wall Sit',
        measure: measureTime,
        fresh: false,
        sets: <SetEntry>[SetEntry.time(0.5), SetEntry.time(0.5)],
      ),
    ]);
    store.pickSet(1);
    final GlobalKey key = GlobalKey();
    await t.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(scaffoldBackgroundColor: OG.ground, fontFamily: 'TestRoboto'),
        home: SessionScreen(store: store),
      ),
    ));
    await t.pump();
    await t.tap(find.byKey(const ValueKey<String>('countdown-start')));
    await t.pump();
    await _save(t, key, 'get_ready_3');
    now = now.add(const Duration(seconds: 2));
    await t.pump(const Duration(milliseconds: 250));
    await _save(t, key, 'get_ready_1');
    store.countdown.cancel();
    await t.pumpWidget(const SizedBox.shrink());
  });
}
