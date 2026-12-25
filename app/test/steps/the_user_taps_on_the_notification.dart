import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/downloads/android_progress_notification.dart';

import '../support/outcome_notification_harness.dart';
import '../support/progress_notification_harness.dart';

/// Usage: the user taps {'Cancel'} on the notification
///
/// A button of the Android progress notification, as the native side
/// delivers it (QueueNotificationTest covers the intent to command mapping),
/// or a button of a finished or attention notification ("Play", "Sign in",
/// "Manage storage"), as the plugin delivers it: the button's id and the
/// notification's payload, routed by the real app.
Future<void> theUserTapsOnTheNotification(
  WidgetTester tester,
  String param1,
) async {
  if (!progressNotificationWorldActive) {
    if (!outcomeWorldActive) {
      throw StateError('No notification is shown to tap "$param1" on');
    }
    await tapOutcomeAction(tester, param1);
    return;
  }
  final world = progressNotificationWorld;
  final command = switch (param1) {
    'Pause' => QueueNotificationCommand.pause,
    'Resume' => QueueNotificationCommand.resume,
    'Cancel' => QueueNotificationCommand.confirmCancel,
    _ => throw ArgumentError(
      'No button "$param1" on the progress notification',
    ),
  };
  world.platform.tap(
    QueueNotificationAction(command, entryId: world.platform.shown.entryId),
  );
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}
