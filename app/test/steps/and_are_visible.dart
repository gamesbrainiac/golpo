import 'package:flutter_test/flutter_test.dart';

/// Usage: {'Dracula'} and {'Bram Stoker'} are visible
Future<void> andAreVisible(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  expect(find.text(param1), findsWidgets);
  expect(find.text(param2), findsWidgets);
}
