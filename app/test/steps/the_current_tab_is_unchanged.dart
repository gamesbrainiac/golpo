import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_screen.dart';
import 'package:golpo/shell/golpo_navigation_bar.dart';

/// Usage: the current tab is unchanged
///
/// The Library tab is still the selected one and its list is still shown.
Future<void> theCurrentTabIsUnchanged(WidgetTester tester) async {
  expect(find.byType(LibraryScreen), findsOneWidget);
  expect(find.byKey(GolpoNavigationBar.indicatorKey('Library')), findsOne);
}
