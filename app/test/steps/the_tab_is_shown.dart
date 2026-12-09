import 'package:flutter_test/flutter_test.dart';

import '../support/shell_harness.dart';

/// Usage: the {'Library'} tab is shown
Future<void> theTabIsShown(WidgetTester tester, String tab) async {
  expect(screenHeading(tab), findsOneWidget);
}
