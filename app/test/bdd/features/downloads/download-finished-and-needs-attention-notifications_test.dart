// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['downloads', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_book_finished_while_the_app_is_in_the_background.dart';
import './../../../steps/the_user_taps_on_the_notification.dart';
import './../../../steps/the_book_starts_playing.dart';
import './../../../steps/the_notification_is_dismissed.dart';
import './../../../steps/an_entry_needs_signin_for_the_plugin.dart';
import './../../../steps/the_plugin_signin_screen_opens.dart';
import './../../../steps/the_entries_resume_after_success.dart';
import './../../../steps/an_entry_stopped_for_low_storage.dart';
import './../../../steps/the_storage_management_screen_opens.dart';
import './../../../steps/titles_finish_within_a_few_minutes.dart';
import './../../../steps/the_notifications_are_shown.dart';
import './../../../steps/one_group_summary_is_shown_with_the_titles_listed.dart';
import './../../../steps/the_later_notifications_make_no_sound.dart';
import './../../../steps/entries_need_the_same_plugin_signin.dart';
import './../../../steps/the_attention_notification_is_shown.dart';
import './../../../steps/one_notification_covers_all_entries.dart';
import './../../../steps/it_has_one_action.dart';
import './../../../steps/the_device_is_locked.dart';
import './../../../steps/any_download_notification_or_live_activity_is_shown.dart';
import './../../../steps/it_contains_titles_and_counts_only.dart';
import './../../../steps/it_never_contains_an_account_name_email_or_plugin_message.dart';
import './../../../steps/the_device_is_offline.dart';
import './../../../steps/the_user_taps_on_a_finished_notification.dart';
import './../../../steps/the_downloaded_book_plays_from_the_device.dart';

void main() {
  group('''Download finished and needs-attention notifications''', () {
    testWidgets('''Play from the notification''', (tester) async {
      await aBookFinishedWhileTheAppIsInTheBackground(tester);
      await theUserTapsOnTheNotification(tester, 'Play');
      await theBookStartsPlaying(tester);
      await theNotificationIsDismissed(tester);
    }, tags: ['wip']);
    testWidgets('''Attention action deep-links''', (tester) async {
      await anEntryNeedsSigninForThePlugin(tester, 'LibriVox');
      await theUserTapsOnTheNotification(tester, 'Sign in');
      await thePluginSigninScreenOpens(tester);
      await theEntriesResumeAfterSuccess(tester);
    }, tags: ['wip']);
    testWidgets('''Other fixes''', (tester) async {
      await anEntryStoppedForLowStorage(tester);
      await theUserTapsOnTheNotification(tester, 'Manage storage');
      await theStorageManagementScreenOpens(tester);
    }, tags: ['wip']);
    testWidgets('''Finished downloads are grouped''', (tester) async {
      await titlesFinishWithinAFewMinutes(tester, 5);
      await theNotificationsAreShown(tester);
      await oneGroupSummaryIsShownWithTheTitlesListed(
        tester,
        '5 audiobooks are ready',
      );
      await theLaterNotificationsMakeNoSound(tester);
    }, tags: ['wip']);
    testWidgets('''Attention notifications are coalesced''', (tester) async {
      await entriesNeedTheSamePluginSignin(tester, 3);
      await theAttentionNotificationIsShown(tester);
      await oneNotificationCoversAllEntries(tester, 3);
      await itHasOneAction(tester, 'Sign in');
    }, tags: ['wip']);
    testWidgets('''No private content on the lock screen''', (tester) async {
      await theDeviceIsLocked(tester);
      await anyDownloadNotificationOrLiveActivityIsShown(tester);
      await itContainsTitlesAndCountsOnly(tester);
      await itNeverContainsAnAccountNameEmailOrPluginMessage(tester);
    }, tags: ['wip']);
    testWidgets('''Offline action''', (tester) async {
      await theDeviceIsOffline(tester);
      await theUserTapsOnAFinishedNotification(tester, 'Play');
      await theDownloadedBookPlaysFromTheDevice(tester);
    }, tags: ['wip']);
  });
}
