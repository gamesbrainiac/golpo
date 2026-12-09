import 'package:flutter_test/flutter_test.dart';

import '../support/shell_harness.dart';

/// Usage: the app is launched for the first time
Future<void> theAppIsLaunchedForTheFirstTime(WidgetTester tester) =>
    pumpGolpoApp(tester);
