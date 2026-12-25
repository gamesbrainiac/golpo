import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/downloads/android_progress_notification.dart';

import '../support/progress_notification_harness.dart';

/// Usage: the user taps {'Cancel'} on the notification
///
/// A button of the Android progress notification, as the native side
/// delivers it (QueueNotificationTest covers the intent to command mapping).
/// The finished and attention notifications' buttons are task SRD-329.
Future<void> theUserTapsOnTheNotification(
  WidgetTester tester,
  String param1,
) async {
  if (!progressNotificationWorldActive) {
    throw UnimplementedError(
      'Step not implemented: the user taps "$param1" '
      'on a finished or attention notification (SRD-329)',
    );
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
