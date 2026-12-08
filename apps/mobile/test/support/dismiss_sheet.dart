import 'package:flutter_test/flutter_test.dart';

/// Closes the top bottom sheet the way a person does now that no sheet has a
/// close button: a tap on the dimmed area above it.
Future<void> dismissSheet(WidgetTester t) async {
  await t.tapAt(const Offset(20, 20));
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
}
