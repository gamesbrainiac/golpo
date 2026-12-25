import 'package:flutter_test/flutter_test.dart';

import '../support/progress_notification_harness.dart';

/// Usage: none is added
///
/// Every summary is of the same title (one notification, one id natively:
/// QueueNotificationContent.ACTIVE_ID) and it was never removed and posted
/// again.
Future<void> noneIsAdded(WidgetTester tester) async {
  final world = progressNotificationWorld;
  expect(world.platform.clears, 0);
  expect(
    {for (final s in world.platform.published) s.entryId},
    {world.focus!.id},
  );
}
