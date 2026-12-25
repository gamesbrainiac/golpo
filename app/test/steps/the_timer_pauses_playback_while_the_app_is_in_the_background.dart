import 'package:flutter_test/flutter_test.dart';

import '../support/sleep_countdown_harness.dart';

/// Usage: the timer pauses playback while the app is in the background
Future<void> theTimerPausesPlaybackWhileTheAppIsInTheBackground(
  WidgetTester tester,
) async {
  await sendAppToBackground(tester);
  await letTimerFire(tester);
}
