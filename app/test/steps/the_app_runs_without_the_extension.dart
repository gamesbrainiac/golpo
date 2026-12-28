import 'package:flutter_test/flutter_test.dart';

import '../support/live_activity_absent_harness.dart';

/// Usage: the app runs without the extension
///
/// The real app over a platform that says the Live Activity part is not
/// there, as it is when a sideloading tool removed the extension.
Future<void> theAppRunsWithoutTheExtension(WidgetTester tester) =>
    pumpAppWithoutTheExtension(tester);
