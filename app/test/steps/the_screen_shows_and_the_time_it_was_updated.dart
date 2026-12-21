import 'package:flutter_test/flutter_test.dart';

/// Usage: the screen shows {'2 credits'} and the time it was updated
Future<void> theScreenShowsAndTheTimeItWasUpdated(
  WidgetTester tester,
  String param1,
) async {
  expect(find.text(param1), findsOneWidget);
  expect(find.text('Updated just now'), findsOneWidget);
}
