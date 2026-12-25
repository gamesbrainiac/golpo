import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/download_notification_harness.dart';
import '../support/progress_notification_harness.dart';

/// Usage: the foreground service still keeps the transfer alive with a minimal system-required notification
///
/// With the app's "Download progress" switch off, the bridge still sends a
/// summary while a title transfers (the workers keep their `dataSync`
/// foreground service), with the switch off and no title: the native side
/// shows only "Golpo / Downloading in the background", no progress, no
/// button (QueueNotificationTest, "progress switch off gives the minimal
/// system-required notification"). The transfer is not paused.
Future<void>
theForegroundServiceStillKeepsTheTransferAliveWithAMinimalSystemrequiredNotification(
  WidgetTester tester,
) async {
  final switches = await appDownloadSwitches(tester);
  final on = await switches.isOn(DownloadNotificationType.progress);
  expect(on, isFalse);
  final world = progressNotificationWorld..progressOn = on;
  await world.titleAt(tester, queued: 1);
  final shown = world.platform.shown;
  expect(shown.progressOn, isFalse);
  expect(shown.title, isEmpty);
  expect(shown.text, isEmpty);
  expect(world.platform.clears, 0);
  expect(world.controller.calls.where((c) => c.startsWith('pause:')), isEmpty);
}
