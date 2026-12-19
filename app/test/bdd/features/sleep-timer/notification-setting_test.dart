// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['sleep-timer', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_user_opens_notification_settings.dart';
import './../../../steps/a_switch_is_shown_on_by_default.dart';
import './../../../steps/android_or_later.dart';
import './../../../steps/the_first_sleep_timer_notification_is_shown.dart';
import './../../../steps/it_uses_the_channel_and_system_channel_settings_can_silence_it.dart';
import './../../../steps/ios_and_permission_never_requested.dart';
import './../../../steps/the_user_starts_a_sleep_timer_for_the_first_time.dart';
import './../../../steps/the_permission_prompt_is_shown_once_and_not_at_app_launch.dart';
import './../../../steps/notification_permission_is_denied.dart';
import './../../../steps/a_timer_runs.dart';
import './../../../steps/the_timer_works_and_no_notification_is_shown.dart';
import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/the_notification_settings_are_open.dart';
import './../../../steps/the_switch_is_focused.dart';
import './../../../steps/it_reads.dart';
import './../../../steps/the_target_is_at_least_points.dart';

void main() {
  group('''Sleep timer notification setting''', () {
    testWidgets('''Switch in settings''', (tester) async {
      await theUserOpensNotificationSettings(tester);
      await aSwitchIsShownOnByDefault(tester, 'Sleep timer');
    }, tags: ['wip']);
    testWidgets('''Android channel''', (tester) async {
      await androidOrLater(tester, 8);
      await theFirstSleepTimerNotificationIsShown(tester);
      await itUsesTheChannelAndSystemChannelSettingsCanSilenceIt(
        tester,
        'Sleep timer',
      );
    }, tags: ['wip']);
    testWidgets('''iOS asks at first timer''', (tester) async {
      await iosAndPermissionNeverRequested(tester);
      await theUserStartsASleepTimerForTheFirstTime(tester);
      await thePermissionPromptIsShownOnceAndNotAtAppLaunch(tester);
    }, tags: ['wip']);
    testWidgets('''Permission denied''', (tester) async {
      await notificationPermissionIsDenied(tester);
      await aTimerRuns(tester);
      await theTimerWorksAndNoNotificationIsShown(tester);
    }, tags: ['wip']);
    testWidgets('''Switch is accessible''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theNotificationSettingsAreOpen(tester);
      await theSwitchIsFocused(tester);
      await itReads(tester, 'Sleep timer notifications, on');
      await theTargetIsAtLeastPoints(tester, 44);
    }, tags: ['wip']);
  });
}
