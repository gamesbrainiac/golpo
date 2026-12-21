import 'package:flutter_test/flutter_test.dart';

/// Usage: the suggestions {'Check the spelling'} and {'Add a plugin'} are shown
Future<void> theSuggestionsAndAreShown(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  expect(find.text(param1), findsOneWidget);
  expect(find.text(param2), findsOneWidget);
}
