import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/shell/golpo_navigation_bar.dart';

/// Usage: the navigation bar is hidden
Future<void> theNavigationBarIsHidden(WidgetTester tester) async {
  expect(find.byType(GolpoNavigationBar), findsNothing);
}
