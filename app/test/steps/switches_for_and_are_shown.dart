import 'package:flutter_test/flutter_test.dart';

import '../support/download_notification_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: switches for {'Download progress'}, {'Download finished'} and {'Needs attention'} are shown
///
/// Each reads as "<name> notifications" with its state, in the Notifications
/// section of Settings, and is a 44 pt target.
Future<void> switchesForAndAreShown(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
) async {
  for (final name in [param1, param2, param3]) {
    final key = downloadSwitchKey(downloadTypeNamed(name));
    await showNotificationSwitch(tester, key);
    expect(find.byKey(key), findsOneWidget, reason: name);
    expect(spokenText(nodeOf(tester, key)), startsWith('$name notifications'));
    expect(
      tester.getSize(find.byKey(key)).height,
      greaterThanOrEqualTo(44),
      reason: name,
    );
  }
}
