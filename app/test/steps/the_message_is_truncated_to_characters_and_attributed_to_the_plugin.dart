import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Usage: the message is truncated to {200} characters and attributed to the plugin
Future<void> theMessageIsTruncatedToCharactersAndAttributedToThePlugin(
  WidgetTester tester,
  num param1,
) async {
  final text = tester.widget<Text>(find.textContaining(' says: ')).data!;
  const prefix = 'LibriVox says: ';
  expect(text, startsWith(prefix));
  final message = text.substring(prefix.length);
  expect(message.runes.length, param1.toInt());
  expect(message, endsWith('…'));
}
