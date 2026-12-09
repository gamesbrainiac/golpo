import 'package:flutter_test/flutter_test.dart';

import '../support/shell_harness.dart';

/// Usage: the {'Search'} screen is shown
Future<void> theScreenIsShown(WidgetTester tester, String screen) async {
  expect(screenHeading(screen), findsOneWidget);
}
