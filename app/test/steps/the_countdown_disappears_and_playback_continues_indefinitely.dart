import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/sleep_timer_text.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/player_ui_harness.dart';
import '../support/sleep_timer_harness.dart';

/// Usage: the countdown disappears and playback continues indefinitely
///
/// No countdown on the control, and half an hour later (longer than the
/// timer would have run) the book still plays.
Future<void> theCountdownDisappearsAndPlaybackContinuesIndefinitely(
  WidgetTester tester,
) async {
  expect(sleepControlTextOf(tester), sleepControlIdleText);
  expect((await appSleepTimer(tester)).state.status, SleepTimerStatus.idle);
  await passPlaybackTime(tester, const Duration(minutes: 20));
  expect(appEngine(tester).state.status, PlaybackStatus.playing);
  expect(sleepControlTextOf(tester), sleepControlIdleText);
}
