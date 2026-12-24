import 'package:flutter_test/flutter_test.dart';

import '../support/sleep_countdown_harness.dart';

/// Usage: the user taps the notification action {'Turn off'}
///
/// The tap arrives the way the platform delivers a button that does not open
/// the app: in the background, with the button's id.
Future<void> theUserTapsTheNotificationAction(
  WidgetTester tester,
  String param1,
) async {
  await tapCountdownAction(tester, param1);
}
