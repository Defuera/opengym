import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opengym/app/deps.dart';
import 'package:opengym/data/file_sharer.dart';
import 'package:opengym/models.dart';
import 'package:opengym/screens/home_screen.dart';
import 'package:opengym/screens/import_screen.dart';
import 'package:opengym/screens/settings_screen.dart';

import 'support/fake_convex_client.dart';
import 'support/test_deps.dart';

class _FakeSharer implements FileSharer {
  final List<String> names = <String>[];
  final List<String> contents = <String>[];

  @override
  Future<void> shareTextFile({required String name, required String content}) async {
    names.add(name);
    contents.add(content);
  }
}

Future<void> _open(WidgetTester t, AppDeps d, Widget screen) async {
  t.view.physicalSize = const Size(900, 2400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: screen));
  await t.pumpAndSettle();
}

Session _recent() {
  final int at = DateTime.now().subtract(const Duration(days: 2)).millisecondsSinceEpoch;
  return Session(
    id: 's',
    kind: 'gym',
    type: 'Gym',
    startedAt: at,
    endedAt: at + 1000,
    exercises: <Exercise>[
      Exercise(id: 'e', name: 'Bench', sets: <SetEntry>[SetEntry(reps: 5, kg: 80, done: true)]),
    ],
  );
}

void main() {
  testWidgets('Home has no import button', (WidgetTester t) async {
    final AppDeps d = await testDeps(FakeConvexClient());
    await _open(t, d, HomeScreen(deps: d));
    expect(find.byIcon(Icons.file_upload_outlined), findsNothing);
    expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
  });

  testWidgets('Settings Import opens the import screen', (WidgetTester t) async {
    final AppDeps d = await testDeps(FakeConvexClient());
    await _open(t, d, SettingsScreen(deps: d));
    await t.tap(find.text('Import'));
    await t.pumpAndSettle();
    expect(find.byType(ImportScreen), findsOneWidget);
  });

  testWidgets('Export with no session says so and shares nothing', (WidgetTester t) async {
    final _FakeSharer sharer = _FakeSharer();
    final AppDeps d = await testDeps(FakeConvexClient(), sharer: sharer);
    await _open(t, d, SettingsScreen(deps: d));
    await t.tap(find.text('Export'));
    await t.pumpAndSettle();
    expect(find.text('Last month'), findsOneWidget);
    expect(find.text('Everything'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey<String>('export-month')));
    await t.pumpAndSettle();
    expect(find.text('Nothing to export for this period.'), findsOneWidget);
    expect(sharer.names, isEmpty);
  });

  testWidgets('Export shares a CSV file of the sessions', (WidgetTester t) async {
    final _FakeSharer sharer = _FakeSharer();
    final AppDeps d = await testDeps(FakeConvexClient(), sessions: <Session>[_recent()], sharer: sharer);
    await _open(t, d, SettingsScreen(deps: d));
    await t.tap(find.text('Export'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey<String>('export-all')));
    await t.pumpAndSettle();
    expect(sharer.names.single, startsWith('gym-days-exercises-'));
    expect(sharer.names.single, endsWith('.csv'));
    expect(sharer.contents.single, contains(',Bench,1,5,80,'));
    expect(find.text('Everything'), findsNothing);
  });
}
