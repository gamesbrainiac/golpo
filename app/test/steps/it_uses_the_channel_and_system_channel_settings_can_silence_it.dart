import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/notification_harness.dart';

/// Usage: it uses the {'Sleep timer'} channel and system channel settings can silence it
///
/// The channel is created lazily, once, under its own id and name, with an
/// importance below the default so it makes no sound; Android lets the user
/// silence or change any channel in the system settings.
Future<void> itUsesTheChannelAndSystemChannelSettingsCanSilenceIt(
  WidgetTester tester,
  String param1,
) async {
  final notifier = testNotifier;
  expect(notifier.shown, hasLength(1));
  expect(notifier.shown.single.channel.name, param1);
  expect(notifier.channels, hasLength(1));
  expect(notifier.channels.single.name, param1);
  expect(notifier.channels.single.id, sleepTimerChannel.id);
  expect(notifier.channels.single.importance, LocalNotificationImportance.low);
}
