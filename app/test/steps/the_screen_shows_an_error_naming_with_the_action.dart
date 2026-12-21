import 'package:flutter_test/flutter_test.dart';

/// Usage: the screen shows an error naming {'Mock Store'} with the action {'Try again'}
Future<void> theScreenShowsAnErrorNamingWithTheAction(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  expect(find.textContaining(param1), findsWidgets);
  expect(find.text(param2), findsOneWidget);
}
