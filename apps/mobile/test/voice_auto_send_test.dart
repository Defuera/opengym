import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opengym/app/deps.dart';
import 'package:opengym/data/transcript_result.dart';
import 'package:opengym/stores/auto_send.dart';
import 'package:opengym/stores/voice_controller.dart';
import 'package:opengym/widgets/composer_bar.dart';

import 'support/chat_fixtures.dart';
import 'support/fake_convex_client.dart';
import 'support/test_deps.dart';

/// ADR-050: after a voice transcript the message sends by itself after 2 seconds, unless it is stopped.
const ValueKey<String> _mic = ValueKey<String>('composer-mic');
const ValueKey<String> _send = ValueKey<String>('composer-send');
const ValueKey<String> _stop = ValueKey<String>('composer-stop-record');
const ValueKey<String> _edit = ValueKey<String>('composer-edit');
const String _heard = 'I did three sets of squats';

Future<(FakeConvexClient, AppDeps)> _open(WidgetTester t) async {
  final FakeConvexClient fake = FakeConvexClient();
  final AppDeps d = await testDeps(fake, voice: FakeVoiceRecorder(), pickers: FakePickers(photo: null));
  await openChat(t, d);
  return (fake, d);
}

/// Records, stops, and lets the transcript arrive (the countdown has just started).
Future<void> _speak(WidgetTester t) async {
  await t.tap(find.byKey(_mic));
  await t.pump();
  await t.tap(find.byKey(_stop));
  for (int i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 10));
  }
}

String _field(WidgetTester t) => t.widget<TextField>(find.byType(TextField)).controller!.text;

void main() {
  testWidgets('a new recording stops the countdown (the controller tells the screen)', (WidgetTester t) async {
    int fired = 0;
    final AutoSend auto = AutoSend(onFire: () => fired++);
    final VoiceController v = VoiceController(
      recorder: FakeVoiceRecorder(),
      transcribe: (_) async => const TranscriptResult.text('x'),
      onText: (_) {},
      onStart: auto.cancel,
    );
    auto.start();
    expect(auto.active, isTrue);
    await v.start();
    expect(auto.active, isFalse);
    await t.pump(const Duration(seconds: 5));
    expect(fired, 0);
    v.dispose();
    auto.dispose();
  });

  test('the delay is 2 seconds', () => expect(autoSendDelay, const Duration(seconds: 2)));

  testWidgets('the transcript sends by itself after 2 seconds, once, as a typed message', (WidgetTester t) async {
    final (FakeConvexClient fake, AppDeps d) = await _open(t);
    await _speak(t);
    expect(find.byKey(_edit), findsOneWidget);
    expect(_field(t), _heard);
    await t.pump(const Duration(milliseconds: 1000));
    expect(fake.sentContexts, isEmpty);
    expect(find.byKey(_edit), findsOneWidget);
    await t.pump(const Duration(milliseconds: 1100));
    await t.pump();
    expect(fake.sentContexts, hasLength(1));
    expect(fake.sentContexts.single?.screen, d.coach.chatContext?.screen ?? 'chat');
    expect(find.text(_heard), findsWidgets); // in the thread
    expect(_field(t), '');
    expect(find.byKey(_edit), findsNothing);
    await t.pump(const Duration(seconds: 5));
    expect(fake.sentContexts, hasLength(1));
  });

  testWidgets('the Edit border fills from 0 to full over the countdown', (WidgetTester t) async {
    await _open(t);
    await _speak(t);
    double? p() => t.widget<ComposerBar>(find.byType(ComposerBar)).countdown;
    expect(p(), lessThan(0.1));
    await t.pump(const Duration(milliseconds: 1000));
    expect(p(), closeTo(0.5, 0.1));
  });

  testWidgets('Edit stops the countdown, focuses the field with the cursor at the end, and never sends', (WidgetTester t) async {
    final (FakeConvexClient fake, AppDeps _) = await _open(t);
    await _speak(t);
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.byKey(_edit));
    await t.pump();
    expect(find.byKey(_edit), findsNothing);
    expect(t.widget<ComposerBar>(find.byType(ComposerBar)).countdown, isNull);
    final TextField f = t.widget<TextField>(find.byType(TextField));
    expect(f.focusNode!.hasFocus, isTrue);
    expect(f.controller!.selection, const TextSelection.collapsed(offset: _heard.length));
    await t.pump(const Duration(seconds: 5));
    expect(fake.sentContexts, isEmpty);
    expect(_field(t), _heard);
    expect(find.byKey(_send), findsOneWidget); // the normal state is back
    await t.tap(find.byKey(_send)); // by hand, as before
    await t.pump();
    expect(fake.sentContexts, hasLength(1));
  });

  testWidgets('during the countdown the slot holds Edit only: no Send, no mic', (WidgetTester t) async {
    final (FakeConvexClient fake, AppDeps _) = await _open(t);
    await _speak(t);
    expect(find.byKey(_edit), findsOneWidget);
    expect(find.byKey(_send), findsNothing);
    expect(find.byKey(_mic), findsNothing);
    await t.pump(const Duration(milliseconds: 600));
    expect(find.byKey(_send), findsNothing);
    await t.pump(const Duration(seconds: 3));
    expect(fake.sentContexts, hasLength(1)); // waiting sends, once
  });

  testWidgets('while transcribing the slot holds one button with a spinner; tapping it cancels', (WidgetTester t) async {
    final (FakeConvexClient fake, AppDeps _) = await _open(t);
    fake.transcribeGate = Completer<void>();
    await t.tap(find.byKey(_mic));
    await t.pump();
    await t.tap(find.byKey(_stop));
    for (int i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 10));
    }
    const ValueKey<String> cancel = ValueKey<String>('composer-cancel-transcribe');
    expect(find.byKey(cancel), findsOneWidget);
    expect(find.descendant(of: find.byKey(cancel), matching: find.byType(CircularProgressIndicator)), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget); // no second spinner
    expect(find.byKey(_send), findsNothing);
    expect(find.byKey(_mic), findsNothing);
    expect(find.byKey(_edit), findsNothing);
    await t.tap(find.byKey(cancel));
    await t.pump();
    expect(find.byKey(cancel), findsNothing);
    fake.transcribeGate!.complete();
    await t.pump(const Duration(seconds: 3));
    expect(fake.sentContexts, isEmpty);
  });

  testWidgets('typing in the field cancels the countdown; the text stays', (WidgetTester t) async {
    final (FakeConvexClient fake, AppDeps _) = await _open(t);
    await _speak(t);
    await t.enterText(find.byType(TextField), '$_heard, and more');
    await t.pump();
    expect(find.byKey(_edit), findsNothing);
    await t.pump(const Duration(seconds: 5));
    expect(fake.sentContexts, isEmpty);
    expect(_field(t), '$_heard, and more');
  });

  testWidgets('tapping into the field cancels the countdown', (WidgetTester t) async {
    final (FakeConvexClient fake, AppDeps _) = await _open(t);
    await _speak(t);
    await t.tap(find.byType(TextField));
    await t.pump();
    expect(find.byKey(_edit), findsNothing);
    await t.pump(const Duration(seconds: 5));
    expect(fake.sentContexts, isEmpty);
    expect(_field(t), _heard);
  });

  testWidgets('opening the attach sheet cancels the countdown', (WidgetTester t) async {
    final (FakeConvexClient fake, AppDeps _) = await _open(t);
    await _speak(t);
    await t.tap(find.byKey(const ValueKey<String>('composer-plus')));
    await t.pumpAndSettle();
    expect(find.byKey(_edit), findsNothing);
    await t.pump(const Duration(seconds: 5));
    expect(fake.sentContexts, isEmpty);
  });

  testWidgets('the app leaving the foreground cancels it; coming back does not send', (WidgetTester t) async {
    final (FakeConvexClient fake, AppDeps _) = await _open(t);
    await _speak(t);
    await t.pump(const Duration(milliseconds: 500));
    for (final AppLifecycleState s in <AppLifecycleState>[
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed, // frames are off while paused, so the screen is checked after resume
    ]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    await t.pump();
    expect(find.byKey(_edit), findsNothing); // stopped on pause; resume does not start it again
    await t.pump(const Duration(seconds: 5));
    expect(fake.sentContexts, isEmpty);
    expect(_field(t), _heard);
  });

  testWidgets('closing the screen during the countdown sends nothing and leaves no timer', (WidgetTester t) async {
    final (FakeConvexClient fake, AppDeps _) = await _open(t);
    await _speak(t);
    await t.pumpWidget(const MaterialApp(home: SizedBox()));
    await t.pump(const Duration(seconds: 5));
    expect(fake.sentContexts, isEmpty);
    expect(t.takeException(), isNull);
  });

  testWidgets('a failed transcript starts no countdown; Try again that works starts it', (WidgetTester t) async {
    final (FakeConvexClient fake, AppDeps _) = await _open(t);
    fake.transcripts.addAll(<TranscriptResult>[
      const TranscriptResult.failed('No speech was heard.'),
      const TranscriptResult.text('my knee hurts'),
    ]);
    await _speak(t);
    expect(find.byKey(_edit), findsNothing);
    await t.pump(const Duration(seconds: 5));
    expect(fake.sentContexts, isEmpty);
    await t.tap(find.text('Try again'));
    for (int i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 10));
    }
    expect(find.byKey(_edit), findsOneWidget);
    await t.pump(const Duration(milliseconds: 2100));
    await t.pump();
    expect(fake.sentContexts, hasLength(1));
    expect(find.text('my knee hurts'), findsWidgets);
  });

  testWidgets('an empty chat send path is not forced: nothing to send leaves the text', (WidgetTester t) async {
    final (FakeConvexClient fake, AppDeps _) = await _open(t);
    fake.transcripts.add(const TranscriptResult.text('   '));
    await _speak(t);
    await t.pump(const Duration(seconds: 3));
    expect(fake.sentContexts, isEmpty);
  });
}
