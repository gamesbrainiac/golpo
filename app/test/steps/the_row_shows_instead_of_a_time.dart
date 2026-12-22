import 'package:flutter_test/flutter_test.dart';

/// Usage: the row shows {'Calculating'} instead of a time
Future<void> theRowShowsInsteadOfATime(
  WidgetTester tester,
  String param1,
) async {
  expect(find.text(param1), findsOneWidget);
  expect(find.textContaining(' left'), findsNothing);
}
