// Visual proof of the exercise sheet and "My exercises" (ADR-048). Not part of
// the normal suite (no _test suffix). Run by path:
//   flutter test test/shots/exercise_sheet_shots.dart
// It writes 1-sheet-ai.png, 2-describe.png, 3-proposal.png and
// 4-my-exercises.png to the shots folder, at 390 px width, pixel ratio 3.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opengym/app/deps.dart';
import 'package:opengym/models.dart';
import 'package:opengym/screens/my_exercises_screen.dart';
import 'package:opengym/stores/exercise_art_store.dart';
import 'package:opengym/theme.dart';

import '../support/art_fixtures.dart';
import '../support/exercise_host.dart';
import '../support/fake_convex_client.dart';
import '../support/load_fonts.dart';

const String _out = '/Users/admin/dw/tasks/drive-gym-days-development-858ja0cc/shots/exercises';

Future<void> _save(WidgetTester t, GlobalKey key, String name) async {
  await t.runAsync(() async {
    final RenderRepaintBoundary b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final ui.Image img = await b.toImage(pixelRatio: 3);
    final ByteData? bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    await Directory(_out).create(recursive: true);
    await File('$_out/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
  });
}

GlobalKey _view(WidgetTester t, double height) {
  t.view.physicalSize = Size(390 * 3, height * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  return GlobalKey();
}

Widget _app(GlobalKey key, Widget home) => RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(scaffoldBackgroundColor: OG.ground, fontFamily: 'TestRoboto'),
        home: home,
      ),
    );

const LibraryExercise _sled = LibraryExercise(
  exerciseId: 'cat:hack-squat',
  name: 'Hack Squat',
  movement: 'Stand on the sled platform with your back on the pad, lower until your knees bend deeply, then press back up.',
  muscles: <String>['quads'],
);

const MyExercise _legPress = MyExercise(
  userExerciseId: 'ux:leg press',
  myName: 'Leg press',
  exercise: _sled,
  timesLogged: 12,
  lastDone: '2026-12-01',
  art: MyExerciseArt(status: 'ready', url: 'https://x.test/legpress.png'),
);

const ExerciseProposal _proposal = ExerciseProposal(
  candidates: <ExerciseCandidate>[
    ExerciseCandidate(
      exerciseId: 'cat:leg-press',
      name: 'Leg Press',
      movement: 'Sit in the machine, feet on the platform, push the platform away until your legs are almost straight.',
    ),
    ExerciseCandidate(
      exerciseId: 'cat:single-leg-press',
      name: 'Single-Leg Press',
      why: 'You said you push with one leg at a time.',
    ),
  ],
  make: ExerciseMake(
    name: 'Leg press',
    movement: 'Sit in the seated machine, push the platform away with both feet, then let it come back slowly.',
  ),
);

Future<AppDeps> _deps(WidgetTester t, FakeConvexClient fake) async {
  final Uint8List png = File('test/assets/legpress_art.png').readAsBytesSync();
  final AppDeps base = await exerciseDeps(t, fake);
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
    art: ExerciseArtStore(client: fake, isConnected: () => true, imageFor: (String u) => MemoryImage(png)),
    programs: base.programs,
    exercises: base.exercises,
  );
}

Future<void> _settle(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
  await settleImage(t);
  await t.pump(const Duration(milliseconds: 400));
}

void main() {
  setUpAll(() async {
    if (await loadTestFonts()) {
      OG.fontFamily = 'TestRoboto';
    }
  });
  tearDownAll(() => OG.fontFamily = null);

  testWidgets('1, 2, 3: the sheet, the describe step and the proposal', (WidgetTester t) async {
    final GlobalKey key = _view(t, 1250);
    final FakeConvexClient fake = FakeConvexClient();
    fake.myExercises.set(<MyExercise>[_legPress]);
    fake.defineResult = _proposal;
    final AppDeps d = await _deps(t, fake);
    await t.pumpWidget(_app(key, SheetHost(deps: d, id: 'ux:leg press')));
    await t.tap(find.byKey(const ValueKey<String>('open')));
    await _settle(t);
    await _save(t, key, '1-sheet-ai');

    t.view.physicalSize = const Size(390 * 3, 844 * 3);
    final Finder not = find.byKey(const ValueKey<String>('understanding-not'));
    await t.tap(not);
    await _settle(t);
    await _save(t, key, '2-describe');

    await t.enterText(
      find.descendant(of: find.byType(TextField), matching: find.byType(EditableText)).first,
      'A seated machine. I sit back, put both feet on the platform and push it away.',
    );
    await t.pump();
    await t.tap(find.byKey(const ValueKey<String>('composer-send')));
    await _settle(t);
    await _save(t, key, '3-proposal');
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('4: My exercises', (WidgetTester t) async {
    final GlobalKey key = _view(t, 1000);
    final FakeConvexClient fake = FakeConvexClient();
    fake.myExercises.set(<MyExercise>[
      const MyExercise(
        userExerciseId: 'ux:flat abs',
        myName: 'Flat abs',
        exercise: LibraryExercise(exerciseId: 'cat:ab-wheel', name: 'Ab Wheel Rollout', movement: 'Roll out and back.'),
        timesLogged: 5,
        lastDone: '2026-12-01',
        art: MyExerciseArt(status: 'ready', url: 'https://x.test/a.png'),
        possiblySameAs: <ExerciseRef>[ExerciseRef(userExerciseId: 'ux:abs', myName: 'Abs flat on floor')],
      ),
      _legPress,
      const MyExercise(
        userExerciseId: 'ux:row',
        myName: 'Cable row',
        understanding: 'person',
        exercise: LibraryExercise(exerciseId: 'cat:row', name: 'Seated Cable Row', movement: 'Pull the handle to your belly.'),
        timesLogged: 9,
        lastDone: '2026-11-27',
        art: MyExerciseArt(status: 'ready', url: 'https://x.test/r.png'),
      ),
      const MyExercise(userExerciseId: 'ux:abs', myName: 'Abs flat on floor', timesLogged: 2, lastDone: '2026-11-20'),
    ]);
    final AppDeps d = await _deps(t, fake);
    await t.pumpWidget(_app(key, MyExercisesScreen(deps: d)));
    await _settle(t);
    await _save(t, key, '4-my-exercises');
    await t.pumpWidget(const SizedBox.shrink());
  });
}
