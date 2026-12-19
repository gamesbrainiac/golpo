// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['sleep-timer', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_platform_is_android.dart';
import './../../../steps/a_timer_is_running.dart';
import './../../../steps/the_sleep_timer_notification_type_is_on.dart';
import './../../../steps/minutes_remain_on_the_timer.dart';
import './../../../steps/a_countdown_notification_shows_with_and.dart';
import './../../../steps/the_countdown_notification_is_shown.dart';
import './../../../steps/the_app_is_in_the_background.dart';
import './../../../steps/the_user_taps_the_notification_action.dart';
import './../../../steps/the_timer_gains_minutes_any_fade_is_cancelled_and_the_countdown_updates.dart';
import './../../../steps/the_screen_is_locked.dart';
import './../../../steps/the_timer_is_cancelled_the_notification_goes_away_and_playback_continues.dart';
import './../../../steps/the_timer_fires.dart';
import './../../../steps/the_countdown_notification_is_removed.dart';
import './../../../steps/the_app_runs_on_ios.dart';
import './../../../steps/a_timer_is_running_on_the_book.dart';
import './../../../steps/the_timer_pauses_playback_while_the_app_is_in_the_background.dart';
import './../../../steps/a_notification_is_posted.dart';
import './../../../steps/the_ios_notification_is_shown.dart';
import './../../../steps/the_user_taps_the_notification.dart';
import './../../../steps/the_player_opens_paused_at_the_stopped_position.dart';
import './../../../steps/the_sleep_timer_notification_type_is_off.dart';
import './../../../steps/a_timer_enters_its_final_minutes_and_later_fires.dart';
import './../../../steps/no_notification_is_shown_on_either_platform_and_the_timer_still_works.dart';
import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/the_countdown_notification_is_shown_with_minutes_left.dart';
import './../../../steps/the_countdown_notification_is_inspected.dart';
import './../../../steps/it_reads_and_the_actions_and.dart';

void main() {
  group('''Sleep timer notifications''', () {
    testWidgets('''Android countdown appears''', (tester) async {
      await thePlatformIsAndroid(tester);
      await aTimerIsRunning(tester);
      await theSleepTimerNotificationTypeIsOn(tester);
      await minutesRemainOnTheTimer(tester, 5);
      await aCountdownNotificationShowsWithAnd(
        tester,
        '5 minutes left',
        'Add 10 min',
        'Turn off',
      );
    }, tags: ['wip']);
    testWidgets('''Add 10 min from the background''', (tester) async {
      await theCountdownNotificationIsShown(tester);
      await theAppIsInTheBackground(tester);
      await theUserTapsTheNotificationAction(tester, 'Add 10 min');
      await theTimerGainsMinutesAnyFadeIsCancelledAndTheCountdownUpdates(
        tester,
        10,
      );
    }, tags: ['wip']);
    testWidgets('''Turn off from the background''', (tester) async {
      await theCountdownNotificationIsShown(tester);
      await theScreenIsLocked(tester);
      await theUserTapsTheNotificationAction(tester, 'Turn off');
      await theTimerIsCancelledTheNotificationGoesAwayAndPlaybackContinues(
        tester,
      );
    }, tags: ['wip']);
    testWidgets('''Notification ends with the timer''', (tester) async {
      await theCountdownNotificationIsShown(tester);
      await theTimerFires(tester);
      await theCountdownNotificationIsRemoved(tester);
    }, tags: ['wip']);
    testWidgets('''iOS notified after the pause''', (tester) async {
      await theAppRunsOnIos(tester);
      await theSleepTimerNotificationTypeIsOn(tester);
      await aTimerIsRunningOnTheBook(tester, 'Dracula');
      await theTimerPausesPlaybackWhileTheAppIsInTheBackground(tester);
      await aNotificationIsPosted(tester, 'Sleep timer paused Dracula');
    }, tags: ['wip']);
    testWidgets('''Tapping the iOS notification''', (tester) async {
      await theIosNotificationIsShown(tester);
      await theUserTapsTheNotification(tester);
      await thePlayerOpensPausedAtTheStoppedPosition(tester);
    }, tags: ['wip']);
    testWidgets('''Type turned off''', (tester) async {
      await theSleepTimerNotificationTypeIsOff(tester);
      await aTimerEntersItsFinalMinutesAndLaterFires(tester);
      await noNotificationIsShownOnEitherPlatformAndTheTimerStillWorks(tester);
    }, tags: ['wip']);
    testWidgets('''Actions are accessible''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theCountdownNotificationIsShownWithMinutesLeft(tester, 4);
      await theCountdownNotificationIsInspected(tester);
      await itReadsAndTheActionsAnd(
        tester,
        'Sleep timer, 4 minutes left',
        'Add 10 minutes',
        'Turn off sleep timer',
      );
    }, tags: ['wip']);
  });
}
