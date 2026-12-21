import 'package:flutter_test/flutter_test.dart';

/// Usage: the chapter title {'<b>Book One</b>'} is displayed as plain text
Future<void> theChapterTitleIsDisplayedAsPlainText(
  WidgetTester tester,
  String param1,
) async {
  expect(find.text(param1), findsOneWidget);
}
