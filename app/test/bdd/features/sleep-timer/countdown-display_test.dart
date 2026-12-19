// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['sleep-timer', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_minute_timer_is_running.dart';
import './../../../steps/the_player_is_visible.dart';
import './../../../steps/the_remaining_time_is_shown_and_updates_each_second.dart';
import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/a_timer_with_minutes_left.dart';
import './../../../steps/the_sleep_timer_control_is_focused.dart';
import './../../../steps/it_reads.dart';

void main() {
  group('''Countdown display''', () {
    testWidgets('''Countdown shown''', (tester) async {
      await aMinuteTimerIsRunning(tester, 15);
      await thePlayerIsVisible(tester);
      await theRemainingTimeIsShownAndUpdatesEachSecond(tester);
    }, tags: ['wip']);
    testWidgets('''Accessible state''', (tester) async {
      await aScreenReaderIsOn(tester);
      await aTimerWithMinutesLeft(tester, 10);
      await theSleepTimerControlIsFocused(tester);
      await itReads(tester, 'Sleep timer, 10 minutes left');
    }, tags: ['wip']);
  });
}
