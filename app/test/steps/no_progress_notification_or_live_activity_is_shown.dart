import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/download_notifier.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/download_notification_harness.dart';
import '../support/notification_harness.dart';

/// Usage: no progress notification or Live Activity is shown
///
/// Nothing was posted on the progress channel. The Live Activity is driven
/// through the same type switch by a later task (3.28); there is no activity
/// surface yet, so there is none to show.
Future<void> noProgressNotificationOrLiveActivityIsShown(
  WidgetTester tester,
) async {
  expect(backgroundPostShown(DownloadNotificationType.progress), isFalse);
  expect(
    testNotifier.shown.where((n) => n.channel == downloadProgressChannel),
    isEmpty,
  );
}
