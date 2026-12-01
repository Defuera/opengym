// Visual proof of the coach loader. Not part of the normal suite (no _test
// suffix). Run by path: flutter test test/shots/coach_loader_shots.dart
// Writes 1-loader.png, 2-loader-slow.png and 3-failed.png to the shots folder.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opengym/theme.dart';
import 'package:opengym/widgets/coach_loader.dart';

import '../support/load_fonts.dart';

const String _out = '/Users/admin/dw/tasks/drive-gym-days-development-858ja0cc/shots/loader';

Future<void> _save(WidgetTester t, GlobalKey key, String name) async {
  await t.runAsync(() async {
    final RenderRepaintBoundary b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final ui.Image img = await b.toImage(pixelRatio: 3);
    final ByteData? bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    await Directory(_out).create(recursive: true);
    await File('$_out/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
  });
}

Widget _app(GlobalKey key, Widget child) => RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(scaffoldBackgroundColor: OG.ground, fontFamily: 'TestRoboto'),
        home: Scaffold(body: Padding(padding: const EdgeInsets.all(16), child: Align(alignment: Alignment.bottomCenter, child: child))),
      ),
    );

void _noop() {}

void main() {
  setUpAll(() async {
    if (await loadTestFonts()) {
      OG.fontFamily = 'TestRoboto';
    }
  });
  tearDownAll(() => OG.fontFamily = null);

  Future<GlobalKey> view(WidgetTester t) async {
    t.view.physicalSize = const Size(390 * 3, 520 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    return GlobalKey();
  }

  testWidgets('1 and 2: the loader, then the slow line', (WidgetTester t) async {
    final GlobalKey key = await view(t);
    await t.pumpWidget(_app(key, const CoachLoader(title: 'Preparing "Home"', actionLabel: 'Start empty now', onAction: _noop)));
    await t.pump(const Duration(milliseconds: 2900));
    await t.pump(const Duration(milliseconds: 600));
    await _save(t, key, '1-loader');
    await t.pump(const Duration(seconds: 20));
    await _save(t, key, '2-loader-slow');
  });

  testWidgets('3: the failure message with both choices', (WidgetTester t) async {
    final GlobalKey key = await view(t);
    await t.pumpWidget(_app(key, CoachFailedCard(message: 'The coach did not answer. No session was made.', onRetry: () {}, onEmpty: () {})));
    await t.pump();
    await _save(t, key, '3-failed');
  });
}
