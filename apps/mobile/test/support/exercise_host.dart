import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opengym/app/deps.dart';
import 'package:opengym/screens/exercise_sheet.dart';
import 'package:opengym/stores/exercise_art_store.dart';

import 'art_fixtures.dart';
import 'chat_fixtures.dart';
import 'fake_convex_client.dart';
import 'test_deps.dart';

/// App deps whose art store loads a tiny local picture for any url, so the
/// pictures of the exercise screens show without a network.
Future<AppDeps> exerciseDeps(WidgetTester t, FakeConvexClient fake, {bool connected = true}) async {
  final Uint8List png = await tinyArtPng(t);
  final AppDeps base = await testDeps(fake, connected: connected, voice: FakeVoiceRecorder());
  return AppDeps(
    client: base.client,
    store: base.store,
    connection: base.connection,
    outbox: base.outbox,
    plans: base.plans,
    dashboard: base.dashboard,
    goals: base.goals,
    entries: base.entries,
    context: base.context,
    coach: base.coach,
    imports: base.imports,
    reviews: base.reviews,
    pickers: base.pickers,
    voice: base.voice,
    about: base.about,
    aiModel: base.aiModel,
    tracker: base.tracker,
    trackerSync: base.trackerSync,
    trackerWriter: base.trackerWriter,
    places: base.places,
    art: ExerciseArtStore(client: fake, isConnected: () => connected, imageFor: (String u) => MemoryImage(png)),
    programs: base.programs,
    exercises: base.exercises,
  );
}

/// A page with one button that opens the exercise sheet of [name] or [id].
class SheetHost extends StatelessWidget {
  const SheetHost({super.key, required this.deps, this.name, this.id});

  final AppDeps deps;
  final String? name;
  final String? id;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: TextButton(
            key: const ValueKey<String>('open'),
            onPressed: () => showExerciseSheet(context, deps, name: name, id: id),
            child: const Text('open'),
          ),
        ),
      );
}

void tallPhone(WidgetTester t, {double w = 390, double h = 900}) {
  t.view.physicalSize = Size(w * 2, h * 2);
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
}

Future<void> openSheet(WidgetTester t, AppDeps d, {String? name, String? id}) async {
  await t.pumpWidget(MaterialApp(home: SheetHost(deps: d, name: name, id: id)));
  await t.tap(find.byKey(const ValueKey<String>('open')));
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
  await settleImage(t);
}

String plain(WidgetTester t, Key key) => t.widget<Text>(find.byKey(key)).textSpan?.toPlainText() ?? t.widget<Text>(find.byKey(key)).data ?? '';
