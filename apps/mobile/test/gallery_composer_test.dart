import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opengym/gallery/stories.dart';
import 'package:opengym/gallery/story_composer.dart';
import 'package:opengym/widgets/composer_bar.dart';

/// The gallery shows the one shared composer in every configuration the app uses.
void main() {
  testWidgets('every preset draws the same ComposerBar', (WidgetTester t) async {
    t.view.physicalSize = const Size(800, 4000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: Builder(builder: (BuildContext c) => composerPresetsStory(c))))));
    expect(find.byType(ComposerBar), findsNWidgets(composerPresets.length));
    // Chat and the voice-only preset differ only by options: the first has a "+", the last has none.
    expect(find.byKey(const ValueKey<String>('composer-mic')), findsNWidgets(composerPresets.length));
    expect(find.byKey(const ValueKey<String>('composer-plus')), findsNWidgets(composerPresets.length - 1));
  });

  testWidgets('the knobs turn the parts on and off', (WidgetTester t) async {
    t.view.physicalSize = const Size(800, 2000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: ComposerKnobsDemo()))));
    expect(find.byKey(const ValueKey<String>('composer-mic')), findsOneWidget);
    await t.tap(find.text('Voice'));
    await t.pump();
    expect(find.byKey(const ValueKey<String>('composer-mic')), findsNothing);
    await t.tap(find.text('Camera'));
    await t.pump();
    expect(find.byKey(const ValueKey<String>('composer-camera')), findsNothing);
  });

  test('the stories list has the composer stories', () {
    final List<String> titles = galleryStories.map((GalleryStory s) => s.title).toList();
    expect(titles, contains('Composer knobs'));
    expect(titles.any((String x) => x.startsWith('Composer configurations')), isTrue);
  });
}
