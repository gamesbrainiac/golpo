import 'package:flutter_test/flutter_test.dart';

import '../support/player_harness.dart';
import '../support/player_ui_harness.dart';
import '../support/sleep_timer_harness.dart';

/// Usage: the remaining time is shown and updates each second
///
/// The control shows the time left (a 15 minute timer shows 15:00 or just
/// under) and, one second of playback later, one second less.
Future<void> theRemainingTimeIsShownAndUpdatesEachSecond(
  WidgetTester tester,
) async {
  final first = sleepControlTextOf(tester);
  expect(first, matches(RegExp(r'^\d+:\d{2}$')));
  expect(first, isNot('Sleep'));
  testPlayer.clock.advance(const Duration(seconds: 1));
  await settlePlayer(tester);
  final second = sleepControlTextOf(tester);
  expect(second, isNot(first));
  expect(_seconds(first) - _seconds(second), 1);
  testPlayer.clock.advance(const Duration(seconds: 1));
  await settlePlayer(tester);
  expect(_seconds(second) - _seconds(sleepControlTextOf(tester)), 1);
}

int _seconds(String clock) {
  final parts = clock.split(':').map(int.parse).toList();
  return parts[0] * 60 + parts[1];
}
