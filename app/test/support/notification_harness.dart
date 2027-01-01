import 'dart:ui' show Tristate;

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart' show Scrollable;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/sleep_timer_providers.dart';
import 'package:golpo/features/settings/notifications_section.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';

import 'player_harness.dart';
import 'player_ui_harness.dart';
import 'settings_section.dart';
import 'shell_harness.dart';

/// The fake local notifier of the running test (never the real plugin).
FakeLocalNotifier get testNotifier => testPlayer.notifier;

/// Opens the Notifications page of Settings, as a user does, and
/// scrolls its switch into view.
Future<void> openNotificationSettings(WidgetTester tester) async {
  await ensureGolpoApp(tester);
  await openSettingsSection(tester, SettingsSection.notifications);
  await tester.scrollUntilVisible(
    find.byKey(sleepTimerNotificationsSwitchKey),
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

/// The semantics node of the notification switch whose spoken label starts
/// with [name], and whether it is on.
({SemanticsNode node, bool on}) notificationSwitch(
  WidgetTester tester,
  String name,
) {
  final node = tester.getSemantics(
    find.bySemanticsLabel(RegExp('^${RegExp.escape(name)}')).first,
  );
  return (
    node: node,
    on: node.getSemanticsData().flagsCollection.isToggled == Tristate.isTrue,
  );
}

/// Shows the first sleep timer notification the way the timer would: through
/// the app's [SleepTimerNotifications] (switch and permission rules apply).
Future<bool> showFirstSleepTimerNotification(WidgetTester tester) async {
  await ensureGolpoApp(tester);
  final notifications = await appContainer(tester)
      .read(sleepTimerNotificationsProvider.future);
  final shown = await notifications.post(
    const LocalNotification(
      id: sleepTimerNotificationId,
      channel: sleepTimerChannel,
      title: 'Sleep timer',
      body: '5 minutes left',
    ),
  );
  await tester.pump();
  return shown;
}
