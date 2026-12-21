// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['downloads', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_user_opens_notification_settings.dart';
import './../../../steps/switches_for_and_are_shown.dart';
import './../../../steps/each_switch_is_on_by_default.dart';
import './../../../steps/android_or_later.dart';
import './../../../steps/the_first_download_starts.dart';
import './../../../steps/the_channels_and_exist.dart';
import './../../../steps/has_low_importance.dart';
import './../../../steps/each_type_posts_only_to_its_own_channel.dart';
import './../../../steps/the_switch_is_off.dart';
import './../../../steps/a_download_runs_in_the_background.dart';
import './../../../steps/no_progress_notification_or_live_activity_is_shown.dart';
import './../../../steps/finished_and_attention_notifications_still_follow_their_switches.dart';
import './../../../steps/android_and_the_switch_is_off.dart';
import './../../../steps/the_foreground_service_still_keeps_the_transfer_alive_with_a_minimal_systemrequired_notification.dart';
import './../../../steps/ios_and_notification_permission_was_never_requested.dart';
import './../../../steps/the_user_starts_the_first_download.dart';
import './../../../steps/the_permission_prompt_is_shown_once.dart';
import './../../../steps/no_permission_prompt_was_shown_at_launch.dart';
import './../../../steps/notification_permission_is_denied.dart';
import './../../../steps/the_downloads_tab_opens.dart';
import './../../../steps/the_hint_is_shown_with_a_link_to_system_settings.dart';
import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/a_download_notification_and_its_actions_are_inspected.dart';
import './../../../steps/the_content_reads_as_one_sentence.dart';
import './../../../steps/the_actions_read_and.dart';

void main() {
  group('''Download notification settings''', () {
    testWidgets('''Three switches''', (tester) async {
      await theUserOpensNotificationSettings(tester);
      await switchesForAndAreShown(
        tester,
        'Download progress',
        'Download finished',
        'Needs attention',
      );
      await eachSwitchIsOnByDefault(tester);
    }, tags: ['wip']);
    testWidgets('''One channel per type''', (tester) async {
      await androidOrLater(tester, 8);
      await theFirstDownloadStarts(tester);
      await theChannelsAndExist(
        tester,
        'Download progress',
        'Download finished',
        'Needs attention',
      );
      await hasLowImportance(tester, 'Download progress');
      await eachTypePostsOnlyToItsOwnChannel(tester);
    }, tags: ['wip']);
    testWidgets('''Progress type off''', (tester) async {
      await theSwitchIsOff(tester, 'Download progress');
      await aDownloadRunsInTheBackground(tester);
      await noProgressNotificationOrLiveActivityIsShown(tester);
      await finishedAndAttentionNotificationsStillFollowTheirSwitches(tester);
    }, tags: ['wip']);
    testWidgets('''Android foreground requirement''', (tester) async {
      await androidAndTheSwitchIsOff(tester, 'Download progress');
      await aDownloadRunsInTheBackground(tester);
      await theForegroundServiceStillKeepsTheTransferAliveWithAMinimalSystemrequiredNotification(
        tester,
      );
    }, tags: ['wip']);
    testWidgets('''iOS asks at first download''', (tester) async {
      await iosAndNotificationPermissionWasNeverRequested(tester);
      await theUserStartsTheFirstDownload(tester);
      await thePermissionPromptIsShownOnce(tester);
      await noPermissionPromptWasShownAtLaunch(tester);
    }, tags: ['wip']);
    testWidgets('''Permission denied shows the settings link''', (
      tester,
    ) async {
      await notificationPermissionIsDenied(tester);
      await theDownloadsTabOpens(tester);
      await theHintIsShownWithALinkToSystemSettings(
        tester,
        'Notifications are off',
      );
    }, tags: ['wip']);
    testWidgets('''Notification actions are accessible''', (tester) async {
      await aScreenReaderIsOn(tester);
      await aDownloadNotificationAndItsActionsAreInspected(tester);
      await theContentReadsAsOneSentence(tester);
      await theActionsReadAnd(
        tester,
        'Pause Dracula',
        'Cancel Dracula',
        'Play Dracula',
        'Sign in to continue Dracula',
      );
    }, tags: ['wip']);
  });
}
