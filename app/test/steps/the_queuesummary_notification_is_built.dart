import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/downloads/android_progress_notification.dart';

import '../support/preparing_world.dart';

/// Usage: the queue-summary notification is built
Future<void> theQueuesummaryNotificationIsBuilt(WidgetTester tester) async {
  preparingWorld.notificationSummary = buildQueueSummary(
    preparingWorld.notificationItems,
    progressOn: true,
  );
}
