import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opengym/theme.dart';
import 'package:opengym/widgets/og_button.dart';

void main() {
  testWidgets('secondary button has a solid border and shadow, and taps', (WidgetTester tester) async {
    int taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: OgButton(onPressed: () => taps++, child: const Text('Keep going')),
          ),
        ),
      ),
    );

    final Iterable<BoxDecoration> boxes = tester
        .widgetList<DecoratedBox>(find.descendant(of: find.byType(OgButton), matching: find.byType(DecoratedBox)))
        .map((DecoratedBox d) => d.decoration)
        .whereType<BoxDecoration>();
    final BoxDecoration box = boxes.firstWhere((BoxDecoration d) => d.border != null);
    expect(box.color, OG.card);
    expect((box.border! as Border).top.style, BorderStyle.solid);
    expect((box.border! as Border).top.color, OG.ink);
    expect(box.boxShadow, isNotEmpty);
    // No custom painter draws a dashed outline.
    expect(
      tester.widgetList<CustomPaint>(find.descendant(of: find.byType(OgButton), matching: find.byType(CustomPaint))).where((CustomPaint c) => c.foregroundPainter != null),
      isEmpty,
    );

    await tester.tap(find.text('Keep going'));
    expect(taps, 1);
  });
}
