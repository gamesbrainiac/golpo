import 'package:flutter_test/flutter_test.dart';

import '../support/shell_harness.dart';

/// Usage: the app is running on the {'Library'} tab
Future<void> theAppIsRunningOnTheTab(WidgetTester tester, String tab) =>
    pumpGolpoApp(tester, location: pathForDestination(tab));
