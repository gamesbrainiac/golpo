import 'package:flutter_test/flutter_test.dart';

import '../support/download_notification_harness.dart';

/// Usage: each switch is on by default
///
/// The three download switches, on the fresh install of the scenario.
Future<void> eachSwitchIsOnByDefault(WidgetTester tester) async {
  for (final (key, title, _) in downloadSwitches) {
    await showNotificationSwitch(tester, key);
    expect(notificationSwitchIsOn(tester, key), isTrue, reason: title);
  }
}
