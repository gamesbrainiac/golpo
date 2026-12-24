import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/sleep_countdown_harness.dart';
import '../support/sleep_timer_harness.dart';

/// Usage: the timer is cancelled, the notification goes away and playback continues
Future<void> theTimerIsCancelledTheNotificationGoesAwayAndPlaybackContinues(
  WidgetTester tester,
) async {
  final timer = await appSleepTimer(tester);
  expect(timer.state.status, SleepTimerStatus.idle);
  expect(countdownNotification(), isNull);
  expect(enginePlaybackStatus(tester), PlaybackStatus.playing);
}
