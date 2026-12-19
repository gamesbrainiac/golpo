// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['sleep-timer', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_timer_is_running.dart';
import './../../../steps/the_user_taps_cancel.dart';
import './../../../steps/the_countdown_disappears_and_playback_continues_indefinitely.dart';
import './../../../steps/a_minute_timer_and_a_locked_screen.dart';
import './../../../steps/minutes_of_playback_pass.dart';
import './../../../steps/playback_fades_and_pauses.dart';
import './../../../steps/the_process_is_killed_and_the_app_restarts.dart';
import './../../../steps/no_timer_is_active.dart';

void main() {
  group('''Cancel and background behaviour''', () {
    testWidgets('''Cancel''', (tester) async {
      await aTimerIsRunning(tester);
      await theUserTapsCancel(tester);
      await theCountdownDisappearsAndPlaybackContinuesIndefinitely(tester);
    }, tags: ['wip']);
    testWidgets('''Locked screen''', (tester) async {
      await aMinuteTimerAndALockedScreen(tester, 5);
      await minutesOfPlaybackPass(tester, 5);
      await playbackFadesAndPauses(tester);
    }, tags: ['wip']);
    testWidgets('''Process killed''', (tester) async {
      await aTimerIsRunning(tester);
      await theProcessIsKilledAndTheAppRestarts(tester);
      await noTimerIsActive(tester);
    }, tags: ['wip']);
  });
}
