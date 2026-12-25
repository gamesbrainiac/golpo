import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/notification_harness.dart';
import '../support/sleep_countdown_harness.dart';

/// Usage: no notification is shown on either platform and the timer still works
///
/// Nothing was posted (neither the Android countdown nor the iOS notice use
/// anything but the one sleep timer id), and the timer still stopped
/// playback.
Future<void> noNotificationIsShownOnEitherPlatformAndTheTimerStillWorks(
  WidgetTester tester,
) async {
  expect(testNotifier.shown, isEmpty);
  expect(testNotifier.active, isEmpty);
  expect(
    enginePlaybackStatus(tester),
    isNot(PlaybackStatus.playing),
    reason: 'the timer still paused playback',
  );
}
