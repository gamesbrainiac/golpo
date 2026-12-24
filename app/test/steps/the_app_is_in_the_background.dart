import 'package:flutter_test/flutter_test.dart';

import '../support/sleep_countdown_harness.dart';

/// Usage: the app is in the background
Future<void> theAppIsInTheBackground(WidgetTester tester) async {
  await sendAppToBackground(tester);
}
