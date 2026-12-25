import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/notification_harness.dart';
import '../support/sleep_countdown_harness.dart';

/// Usage: the user taps the notification
///
/// The tap on the notification's body, as the system hands it back: its own
/// payload, no button, with the app brought to the front first.
Future<void> theUserTapsTheNotification(WidgetTester tester) async {
  await bringAppToFront(tester);
  testNotifier.tap(payload: sleepTimerNotificationPayload);
  await tester.pump();
  await tester.pumpAndSettle();
}
