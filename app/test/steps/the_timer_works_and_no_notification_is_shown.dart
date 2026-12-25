import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/notification_harness.dart';
import '../support/sleep_countdown_harness.dart';

/// Usage: the timer works and no notification is shown
///
/// The timer fired and stopped playback; no notification was shown, and the
/// refused permission was asked at most once (no prompt loop).
Future<void> theTimerWorksAndNoNotificationIsShown(WidgetTester tester) async {
  expect(enginePlaybackStatus(tester), isNot(PlaybackStatus.playing));
  expect(testNotifier.shown, isEmpty);
  expect(testNotifier.requests, lessThanOrEqualTo(1));
}
