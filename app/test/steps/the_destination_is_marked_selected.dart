import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/shell/golpo_navigation_bar.dart';

/// Usage: the {'Search'} destination is marked selected
Future<void> theDestinationIsMarkedSelected(
  WidgetTester tester,
  String destination,
) async {
  expect(find.byKey(GolpoNavigationBar.indicatorKey(destination)), findsOne);
}
