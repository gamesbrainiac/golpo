import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/shell/golpo_navigation_bar.dart';

/// Usage: the bottom bar is not shown
Future<void> theBottomBarIsNotShown(WidgetTester tester) async {
  expect(find.byType(GolpoNavigationBar), findsNothing);
}
