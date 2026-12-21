import 'package:flutter_test/flutter_test.dart';

/// Usage: the user taps {'Use 1 credit'}
///
/// Taps the one control on screen whose text is the label, as a finger
/// would, and lets the screen settle.
Future<void> theUserTaps(WidgetTester tester, String param1) async {
  final target = find.text(param1);
  expect(target, findsOneWidget, reason: 'no control "$param1" on screen');
  await tester.tap(target);
  await tester.pumpAndSettle();
}
