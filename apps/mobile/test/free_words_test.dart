import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opengym/app/deps.dart';
import 'package:opengym/data/convex_types.dart';
import 'package:opengym/data/upload_item.dart';
import 'package:opengym/models.dart';
import 'package:opengym/screens/activity_log_form.dart';
import 'package:opengym/screens/composer_field.dart';
import 'package:opengym/screens/home_screen.dart';
import 'package:opengym/screens/limit_sheets.dart';
import 'package:opengym/screens/session_edit_screen.dart';
import 'package:opengym/screens/start_flow.dart';
import 'package:opengym/stores/composer_controller.dart';
import 'package:opengym/widgets/composer_bar.dart';
import 'package:opengym/widgets/composer_options.dart';
import 'package:opengym/widgets/og_button.dart';

import 'support/chat_fixtures.dart';
import 'support/fake_convex_client.dart';
import 'support/sheet_fixtures.dart';
import 'support/test_deps.dart';

/// ADR-043, addendum 2026-12-09: every place with free words has the same input as the chat
/// (text, voice, photos, files). Where a screen has its own action button, a voice transcript only
/// lands in the field and the countdown is off, so a recording never starts or saves by itself.
const ValueKey<String> _mic = ValueKey<String>('composer-mic');
const ValueKey<String> _plus = ValueKey<String>('composer-plus');
const ValueKey<String> _camera = ValueKey<String>('composer-camera');
const ValueKey<String> _edit = ValueKey<String>('composer-edit');
const String _heard = 'I did three sets of squats'; // what the fake server hears

UploadItem _photo(String name) => UploadItem(path: name, name: name, bytes: tinyPng);

/// Records and transcribes through the fakes. Nothing may start or save while the clock runs on.
Future<void> _speak(WidgetTester t) async {
  await t.tap(find.byKey(_mic));
  await t.pump();
  await t.tap(find.byKey(const ValueKey<String>('composer-stop-record')));
  for (int i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 20));
  }
  await t.pump(const Duration(seconds: 5)); // the chat's 2-second countdown would have fired by now
}

Future<void> _pickFromLibrary(WidgetTester t) async {
  await t.tap(find.byKey(_plus));
  await t.pumpAndSettle();
  await t.tap(find.text('Photo library'));
  await t.pumpAndSettle();
}

Future<(FakeConvexClient, AppDeps)> _home(WidgetTester t, FakePickers pickers, {bool connected = true}) async {
  t.view.physicalSize = const Size(800, 2000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  return openHome(t, connected: connected, pickers: pickers, voice: FakeVoiceRecorder());
}

int _uploads(FakeConvexClient f) => f.calls.where((String c) => c.startsWith('uploadFile')).length;

void main() {
  group('Start: the note under a type', () {
    testWidgets('has voice, camera and "+", and no send button', (WidgetTester t) async {
      await _home(t, FakePickers());
      await openStart(t);
      await pickType(t, 'Gym');
      for (final ValueKey<String> k in <ValueKey<String>>[_mic, _plus, _camera]) {
        expect(find.byKey(k), findsOneWidget, reason: '$k');
      }
      expect(find.byKey(const ValueKey<String>('composer-send')), findsNothing);
    });

    testWidgets('a picked photo uploads once and its id goes with the one request', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _home(t, FakePickers()..photos = <UploadItem>[_photo('a.png')]);
      await openStart(t);
      await pickType(t, 'Gym');
      await _pickFromLibrary(t);
      await t.enterText(find.byType(TextField), 'my knee, see the photo');
      await t.pump();
      await t.tap(find.text('Start'));
      await t.pump();
      await t.pump();
      expect(_uploads(fake), 1);
      expect(fake.startSent, hasLength(1));
      expect(fake.startSent.single.$2, 'my knee, see the photo');
      expect(fake.startFileIds.single, hasLength(1));
      expect(fake.calls, contains('uploadFile:${fake.startFileIds.single!.single}'));
    });

    testWidgets('a photo alone (no note) still goes with the request', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _home(t, FakePickers()..photos = <UploadItem>[_photo('a.png')]);
      await openStart(t);
      await pickType(t, 'Gym');
      await _pickFromLibrary(t);
      await t.tap(find.text('Start'));
      await t.pump();
      await t.pump();
      expect(fake.startSent.single.$2, isNull);
      expect(fake.startFileIds.single, hasLength(1));
    });

    testWidgets('no file: no fileIds on the request', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _home(t, FakePickers());
      await openStart(t);
      await pickType(t, 'Gym');
      await t.tap(find.text('Start'));
      await t.pump();
      expect(fake.startFileIds.single, anyOf(isNull, isEmpty));
      expect(_uploads(fake), 0);
    });

    testWidgets('voice: the transcript lands in the field and nothing starts', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _home(t, FakePickers());
      await openStart(t);
      await pickType(t, 'Gym');
      await _speak(t);
      expect(find.widgetWithText(TextField, _heard), findsOneWidget);
      expect(fake.transcribedFiles, hasLength(1));
      expect(find.byKey(_edit), findsNothing); // the countdown is off here
      expect(fake.startSent, isEmpty);
      expect(find.textContaining('Preparing'), findsNothing);
    });

    testWidgets('a failed upload makes no request, says so, and keeps the files', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _home(t, FakePickers()..photos = <UploadItem>[_photo('a.png')]);
      await openStart(t);
      await pickType(t, 'Gym');
      await _pickFromLibrary(t);
      fake.failUpload = const ConvexCallException('boom');
      await t.tap(find.text('Start'));
      await t.pumpAndSettle();
      expect(fake.startSent, isEmpty);
      expect(find.text('Could not upload the files. No session was made.'), findsOneWidget);
    });
  });

  group('Start: Other', () {
    Future<void> openOtherStep(WidgetTester t) async {
      await openStart(t);
      await openOther(t);
    }

    testWidgets('has voice, camera and "+"; a photo goes with the request (no name)', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _home(t, FakePickers()..photos = <UploadItem>[_photo('a.png')]);
      await openOtherStep(t);
      for (final ValueKey<String> k in <ValueKey<String>>[_mic, _plus, _camera]) {
        expect(find.byKey(k), findsOneWidget, reason: '$k');
      }
      await _pickFromLibrary(t);
      await t.enterText(find.byType(TextField), 'a session for this hotel gym');
      await t.pump();
      await t.tap(find.text('Start'));
      await t.pump();
      await t.pump();
      expect(fake.startNames.single, isNull);
      expect(fake.startFileIds.single, hasLength(1));
      expect(_uploads(fake), 1);
    });

    testWidgets('voice: the transcript lands in the field and nothing starts', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps _) = await _home(t, FakePickers());
      await openOtherStep(t);
      await _speak(t);
      expect(find.widgetWithText(TextField, _heard), findsOneWidget);
      expect(fake.startSent, isEmpty);
      expect(t.widget<OgButton>(find.ancestor(of: find.text('Start'), matching: find.byType(OgButton))).onPressed, isNotNull);
    });
  });

  group('Log by text', () {
    Future<(FakeConvexClient, AppDeps)> openForm(WidgetTester t, FakePickers pickers) async {
      final (FakeConvexClient, AppDeps) r = await _home(t, pickers);
      openLogForm(Navigator.of(t.element(find.byType(HomeScreen))), r.$2, 'Run');
      await t.pumpAndSettle();
      return r;
    }

    testWidgets('has voice, camera and "+"; a photo uploads once and its id reaches the logText command', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps d) = await openForm(t, FakePickers()..photos = <UploadItem>[_photo('a.png')]);
      for (final ValueKey<String> k in <ValueKey<String>>[_mic, _plus, _camera]) {
        expect(find.byKey(k), findsOneWidget, reason: '$k');
      }
      await _pickFromLibrary(t);
      await t.enterText(find.byType(TextField), '45 min, 8 km, see the watch');
      await t.pump();
      await t.tap(find.text('Log'));
      await t.pumpAndSettle();
      final String id = d.store.sessions.last.id;
      expect(_uploads(fake), 1);
      expect(fake.loggedTexts[id]!.$2, '45 min, 8 km, see the watch');
      expect(fake.loggedFileIds[id], hasLength(1));
      expect(fake.calls, contains('uploadFile:${fake.loggedFileIds[id]!.single}'));
    });

    testWidgets('without a file the command has no fileIds', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps d) = await openForm(t, FakePickers());
      await t.enterText(find.byType(TextField), '45 min');
      await t.pump();
      await t.tap(find.text('Log'));
      await t.pumpAndSettle();
      expect(fake.loggedFileIds[d.store.sessions.last.id], anyOf(isNull, isEmpty));
    });

    testWidgets('voice: the transcript lands in the field and nothing is logged', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps d) = await openForm(t, FakePickers());
      final int before = d.store.sessions.length;
      await _speak(t);
      expect(find.widgetWithText(TextField, _heard), findsOneWidget);
      expect(d.store.sessions.length, before);
      expect(fake.loggedTexts, isEmpty);
      expect(find.byKey(_edit), findsNothing);
    });

    testWidgets('a failed upload logs nothing and says so', (WidgetTester t) async {
      final (FakeConvexClient fake, AppDeps d) = await openForm(t, FakePickers()..photos = <UploadItem>[_photo('a.png')]);
      final int before = d.store.sessions.length;
      await _pickFromLibrary(t);
      await t.enterText(find.byType(TextField), '45 min');
      await t.pump();
      fake.failUpload = const ConvexCallException('boom');
      await t.tap(find.text('Log'));
      await t.pumpAndSettle();
      expect(d.store.sessions.length, before);
      expect(find.byKey(const ValueKey<String>('log-error')), findsOneWidget);
      expect(find.byType(ActivityLogForm), findsOneWidget);
    });
  });

  group('Voice-only places (a file has no destination)', () {
    testWidgets('the note of a session edit has the mic and no "+" or camera; the transcript only lands', (WidgetTester t) async {
      final FakeConvexClient fake = FakeConvexClient();
      final AppDeps d = await testDeps(fake, voice: FakeVoiceRecorder());
      final Session s = Session(id: 's', kind: 'activity', type: 'Run', startedAt: 1000, endedAt: 2000, exercises: <Exercise>[], note: 'easy');
      await t.pumpWidget(MaterialApp(home: SessionEditScreen(deps: d, session: s)));
      await t.pump();
      await t.scrollUntilVisible(find.byKey(_mic), 200, scrollable: find.byType(Scrollable).first);
      expect(find.byKey(_mic), findsOneWidget);
      expect(find.byKey(_plus), findsNothing);
      expect(find.byKey(_camera), findsNothing);
      await _speak(t);
      expect(find.widgetWithText(TextField, 'easy $_heard'), findsOneWidget);
      expect(find.byKey(_edit), findsNothing);
    });

    testWidgets('the rule sheet has the mic and no "+" or camera', (WidgetTester t) async {
      final FakeConvexClient fake = FakeConvexClient();
      final AppDeps d = await testDeps(fake, voice: FakeVoiceRecorder());
      await t.pumpWidget(MaterialApp(
        home: Builder(
          builder: (BuildContext c) => TextButton(
            onPressed: () => showRuleSheet(c, exercises: const <String>['Squat'], deps: d),
            child: const Text('open'),
          ),
        ),
      ));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      expect(find.byKey(_mic), findsOneWidget);
      expect(find.byKey(_plus), findsNothing);
      await _speak(t);
      expect(find.widgetWithText(TextField, _heard), findsOneWidget);
    });
  });

  group('ComposerField options (every combination renders from the same widget)', () {
    Future<(FakeConvexClient, AppDeps, ComposerController)> field(WidgetTester t, ComposerOptions o, {VoidCallback? onSend}) async {
      final FakeConvexClient fake = FakeConvexClient();
      final AppDeps d = await testDeps(fake, voice: FakeVoiceRecorder(), pickers: FakePickers());
      final ComposerController c = ComposerController();
      addTearDown(c.dispose);
      await t.pumpWidget(MaterialApp(home: Scaffold(body: Align(alignment: Alignment.bottomCenter, child: ComposerField(deps: d, controller: c, options: o, onSend: onSend)))));
      return (fake, d, c);
    }

    testWidgets('voice off: no mic; attach off: no "+"; camera off: no camera', (WidgetTester t) async {
      await field(t, const ComposerOptions(voice: false, attach: false, camera: false));
      expect(find.byKey(_mic), findsNothing);
      expect(find.byKey(_plus), findsNothing);
      expect(find.byKey(_camera), findsNothing);
    });

    testWidgets('chat options: the countdown starts after a transcript and ends in the send', (WidgetTester t) async {
      int sent = 0;
      await field(t, const ComposerOptions.chat(), onSend: () => sent++);
      await _speakNoWait(t);
      expect(find.byKey(_edit), findsOneWidget);
      await t.pump(const Duration(seconds: 3));
      expect(sent, 1);
    });

    testWidgets('autoSend off: the same transcript lands and nothing is sent', (WidgetTester t) async {
      int sent = 0;
      await field(t, const ComposerOptions(autoSend: false), onSend: () => sent++);
      await _speakNoWait(t);
      expect(find.byKey(_edit), findsNothing);
      await t.pump(const Duration(seconds: 3));
      expect(sent, 0);
    });

    testWidgets('images only: a file that is not an image is refused with a line', (WidgetTester t) async {
      final FakeConvexClient fake = FakeConvexClient();
      final FakePickers pickers = FakePickers(files: <UploadItem>[const UploadItem(path: 'p.pdf', name: 'p.pdf', bytes: <int>[1])]);
      final AppDeps d = await testDeps(fake, pickers: pickers);
      final ComposerController c = ComposerController();
      addTearDown(c.dispose);
      await t.pumpWidget(MaterialApp(home: Scaffold(body: Align(alignment: Alignment.bottomCenter, child: ComposerField(deps: d, controller: c, options: const ComposerOptions(imagesOnly: true, noun: 'comment'))))));
      await t.tap(find.byKey(_plus));
      await t.pumpAndSettle();
      await t.tap(find.text('File'));
      await t.pumpAndSettle();
      expect(find.text('A comment holds photos only.'), findsOneWidget);
      expect(c.files.items, isEmpty);
    });

    testWidgets('the file limit shows a line and keeps the first files', (WidgetTester t) async {
      final FakeConvexClient fake = FakeConvexClient();
      final FakePickers pickers = FakePickers()..photos = <UploadItem>[_photo('a.png'), _photo('b.png'), _photo('c.png')];
      final AppDeps d = await testDeps(fake, pickers: pickers);
      final ComposerController c = ComposerController();
      addTearDown(c.dispose);
      await t.pumpWidget(MaterialApp(home: Scaffold(body: Align(alignment: Alignment.bottomCenter, child: ComposerField(deps: d, controller: c, options: const ComposerOptions(maxFiles: 2))))));
      await t.tap(find.byKey(_plus));
      await t.pumpAndSettle();
      await t.tap(find.text('Photo library'));
      await t.pumpAndSettle();
      expect(c.files.items, hasLength(2));
      expect(find.text('A message holds up to 2 files.'), findsOneWidget);
    });

    testWidgets('uploadAll reuses the ids after a failure, so a file goes up once', (WidgetTester t) async {
      final FakeConvexClient fake = FakeConvexClient();
      final AppDeps d = await testDeps(fake);
      final ComposerController c = ComposerController();
      addTearDown(c.dispose);
      c.files.add(_photo('a.png'));
      c.files.add(_photo('b.png'));
      fake.failUpload = const ConvexCallException('boom');
      await expectLater(c.uploadAll(d.client, d.coach), throwsA(isA<ConvexCallException>()));
      final List<String> ids = await c.uploadAll(d.client, d.coach);
      expect(ids, hasLength(2));
      expect(_uploads(fake), 2);
    });
  });

  testWidgets('ComposerBar is one widget: every option set builds from it', (WidgetTester t) async {
    final FakeConvexClient fake = FakeConvexClient();
    final AppDeps d = await testDeps(fake, voice: FakeVoiceRecorder(), pickers: FakePickers());
    final ComposerController c = ComposerController();
    addTearDown(c.dispose);
    for (final ComposerOptions o in const <ComposerOptions>[
      ComposerOptions.chat(),
      ComposerOptions.field(),
      ComposerOptions.textAndVoice(),
      ComposerOptions(voice: false),
    ]) {
      await t.pumpWidget(MaterialApp(home: Scaffold(body: Align(alignment: Alignment.bottomCenter, child: ComposerField(deps: d, controller: c, options: o, onSend: () {})))));
      expect(find.byType(ComposerBar), findsOneWidget);
    }
  });
}

Future<void> _speakNoWait(WidgetTester t) async {
  await t.tap(find.byKey(_mic));
  await t.pump();
  await t.tap(find.byKey(const ValueKey<String>('composer-stop-record')));
  for (int i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 20));
  }
}
