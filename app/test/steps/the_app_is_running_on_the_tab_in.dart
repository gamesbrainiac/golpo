import 'package:flutter_test/flutter_test.dart';

import '../support/device_fixtures.dart';
import '../support/shell_harness.dart';

/// Usage: the app is running on the {'Library'} tab in {'portrait'}
Future<void> theAppIsRunningOnTheTabIn(
  WidgetTester tester,
  String tab,
  String orientation,
) {
  device.landscape = orientation == 'landscape';
  return pumpGolpoApp(tester, location: pathForDestination(tab));
}
