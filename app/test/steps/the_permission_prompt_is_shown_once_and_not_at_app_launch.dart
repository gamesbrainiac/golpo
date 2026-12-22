import 'package:flutter_test/flutter_test.dart';

import '../support/notification_harness.dart';
import '../support/sleep_timer_harness.dart';

/// Usage: the permission prompt is shown once and not at app launch
///
/// The prompt came with the first timer (the Given step proved none came at
/// launch); a second timer, even after the first was cancelled, asks again
/// for nothing.
Future<void> thePermissionPromptIsShownOnceAndNotAtAppLaunch(
  WidgetTester tester,
) async {
  expect(testNotifier.requests, 1);
  final timer = await appSleepTimer(tester)
    ..cancel();
  await tester.pump();
  timer.startPreset(15);
  await tester.pump();
  expect(testNotifier.requests, 1);
}
