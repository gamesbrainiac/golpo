import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/progress_notification_harness.dart';

/// Usage: no entry remains active or queued
Future<void> noEntryRemainsActiveOrQueued(WidgetTester tester) async {
  final world = progressNotificationWorld;
  await world.settle(tester);
  expect(
    world.controller.current.where(
      (i) =>
          i.entry.state == DownloadEntryState.active ||
          i.entry.state == DownloadEntryState.queued ||
          i.entry.state == DownloadEntryState.waiting,
    ),
    isEmpty,
  );
}
