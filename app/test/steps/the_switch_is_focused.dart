import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/notifications_section.dart';

import '../support/player_ui_harness.dart';

/// Usage: the switch is focused
///
/// A screen reader lands on the "Sleep timer" notification switch in
/// Settings. The node it reads is kept for the steps that check what it says
/// and how big it is. Only the notification settings scenario uses this step.
Future<void> theSwitchIsFocused(WidgetTester tester) async {
  ensureScreenReader(tester);
  playerScenario.focusedNode = nodeOf(tester, sleepTimerNotificationsSwitchKey);
}
