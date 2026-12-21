import 'package:flutter_test/flutter_test.dart';

/// Usage: the screen shows {'No results for dracula'}
Future<void> theScreenShows(WidgetTester tester, String param1) async {
  expect(find.text(param1), findsOneWidget);
}
