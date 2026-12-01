import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opengym/widgets/coach_loader.dart';

Widget _wrap(Widget w, {bool still = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: still),
        child: Scaffold(body: Center(child: w)),
      ),
    );

String _line(WidgetTester t) => t.widget<Text>(find.byKey(const ValueKey<String>('loader-line'))).data!;

void main() {
  test('about ten steps, no exclamation marks, short lines', () {
    expect(coachLoaderSteps.length, inInclusiveRange(8, 12));
    for (final CoachLoaderStep s in coachLoaderSteps) {
      expect(s.line.contains('!'), isFalse);
      expect(s.line.length, lessThan(40));
    }
  });

  testWidgets('the line and the icon change every 2.5 s and the list loops', (WidgetTester t) async {
    await t.pumpWidget(_wrap(const CoachLoader(title: 'Preparing')));
    expect(_line(t), coachLoaderSteps[0].line);
    expect(find.byIcon(coachLoaderSteps[0].icon), findsOneWidget);
    await t.pump(const Duration(milliseconds: 2500));
    await t.pump(const Duration(milliseconds: 500));
    expect(_line(t), coachLoaderSteps[1].line);
    expect(find.byIcon(coachLoaderSteps[1].icon), findsOneWidget);
    for (int i = 2; i <= coachLoaderSteps.length; i++) {
      await t.pump(const Duration(milliseconds: 2500));
    }
    await t.pump(const Duration(milliseconds: 500));
    expect(_line(t), coachLoaderSteps[0].line); // looped
  });

  testWidgets('the longer-than-expected line comes after 20 s and stays', (WidgetTester t) async {
    await t.pumpWidget(_wrap(const CoachLoader(title: 'Preparing')));
    const String slow = 'This takes longer than expected. Still working.';
    await t.pump(const Duration(seconds: 19));
    expect(find.text(slow), findsNothing);
    await t.pump(const Duration(seconds: 2));
    expect(find.text(slow), findsOneWidget);
    await t.pump(const Duration(seconds: 60));
    expect(find.text(slow), findsOneWidget);
  });

  testWidgets('with reduced motion the line changes with no fade', (WidgetTester t) async {
    await t.pumpWidget(_wrap(const CoachLoader(title: 'Preparing'), still: true));
    await t.pump(const Duration(milliseconds: 2500));
    await t.pump(); // one frame, no fade time
    expect(_line(t), coachLoaderSteps[1].line);
    expect(find.text(coachLoaderSteps[0].line), findsNothing);
  });

  testWidgets('the way out is shown and works', (WidgetTester t) async {
    int taps = 0;
    await t.pumpWidget(_wrap(CoachLoader(title: 'Preparing', actionLabel: 'Start empty now', onAction: () => taps++)));
    await t.tap(find.text('Start empty now'));
    expect(taps, 1);
  });

  testWidgets('the failure card shows the message and both choices', (WidgetTester t) async {
    int again = 0, empty = 0;
    await t.pumpWidget(_wrap(CoachFailedCard(
      message: 'The coach did not answer. No session was made.',
      onRetry: () => again++,
      onEmpty: () => empty++,
    )));
    expect(find.text('The coach did not answer. No session was made.'), findsOneWidget);
    await t.tap(find.text('Try again'));
    await t.tap(find.text('Start an empty session'));
    expect((again, empty), (1, 1));
  });
}
