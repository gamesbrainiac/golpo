import 'package:flutter_test/flutter_test.dart';

import '../support/player_text_layout_harness.dart';

/// Usage: the text column does not exceed {70} characters
///
/// The first line of a paragraph of the open text holds no more than that.
Future<void> theTextColumnDoesNotExceedCharacters(
  WidgetTester tester,
  num param1,
) async {
  final chars = firstLineChars(tester, 'C1P12S1');
  expect(chars, lessThanOrEqualTo(param1.toInt()));
  expect(chars, greaterThan(20), reason: 'a real line of text');
}
