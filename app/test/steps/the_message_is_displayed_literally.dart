import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Usage: the message is displayed literally
Future<void> theMessageIsDisplayedLiterally(WidgetTester tester) async {
  final shown = tester.widget<Text>(find.textContaining(' says: '));
  expect(shown.textSpan, isNull, reason: 'plain text, no spans or links');
  expect(
    shown.data,
    contains('<b>Pay now</b> <a href="https://evil.example/pay">'),
  );
}
