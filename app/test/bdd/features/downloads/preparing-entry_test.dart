// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['downloads', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_book_screen_is_open.dart';
import './../../../steps/getdownload_of_answers_preparing_with_provider_and_progress.dart';
import './../../../steps/the_user_taps_on_the_book_screen.dart';
import './../../../steps/the_user_opens_the_downloads_tab.dart';
import './../../../steps/the_active_section_lists_the_title_with.dart';
import './../../../steps/the_preparing_entry_shows.dart';
import './../../../steps/the_preparing_entrys_progress_bar_is_at_percent.dart';
import './../../../steps/the_preparing_entry_offers.dart';
import './../../../steps/getdownload_of_answers_preparing_with_provider_and_no_progress_or_stage.dart';
import './../../../steps/the_preparing_entrys_progress_bar_is_indeterminate.dart';
import './../../../steps/getdownload_of_answers_preparing_with_provider_progress_and_stage.dart';
import './../../../steps/the_preparing_entry_does_not_offer.dart';
import './../../../steps/seconds_pass.dart';
import './../../../steps/getdownload_of_has_been_called_times.dart';
import './../../../steps/getdownload_of_answers_preparing_with_no_preparing_detail.dart';
import './../../../steps/getdownload_of_answers_preparing_with_provider_and_progress_then_with_progress.dart';
import './../../../steps/the_user_leaves_the_book_screen.dart';
import './../../../steps/the_downloads_tab_lists_the_preparing_entry_of_the_title.dart';
import './../../../steps/the_user_taps_on_the_preparing_entry.dart';
import './../../../steps/the_downloads_tab_lists_no_entry_for_the_title.dart';
import './../../../steps/no_further_getdownload_call_is_made.dart';
import './../../../steps/the_device_goes_offline_for_seconds.dart';
import './../../../steps/the_device_comes_back_online.dart';
import './../../../steps/a_download_is_preparing_with_provider_and_another_title_is_transferring.dart';
import './../../../steps/the_queuesummary_notification_is_built.dart';
import './../../../steps/the_notification_names_only_the_transferring_title.dart';
import './../../../steps/the_notification_counts_nothing_for_the_preparing_title.dart';
import './../../../steps/the_notification_contains_no_provider_name.dart';

void main() {
  group('''A preparing download is a Downloads entry''', () {
    testWidgets('''Preparing entry with the provider's progress''', (
      tester,
    ) async {
      await theBookScreenIsOpen(tester, 'LibriVox');
      await getdownloadOfAnswersPreparingWithProviderAndProgress(
        tester,
        'LibriVox',
        'Premiumize',
        0.42,
      );
      await theUserTapsOnTheBookScreen(tester, 'Download');
      await theUserOpensTheDownloadsTab(tester);
      await theActiveSectionListsTheTitleWith(tester, 'Preparing download');
      await thePreparingEntryShows(
        tester,
        'Sent to Premiumize. Preparing: 42%',
      );
      await thePreparingEntrysProgressBarIsAtPercent(tester, 42);
      await thePreparingEntryShows(tester, 'Waiting less than a minute');
      await thePreparingEntryOffers(tester, 'Cancel');
    });
    testWidgets('''Preparing entry without progress''', (tester) async {
      await theBookScreenIsOpen(tester, 'LibriVox');
      await getdownloadOfAnswersPreparingWithProviderAndNoProgressOrStage(
        tester,
        'LibriVox',
        'TorBox',
      );
      await theUserTapsOnTheBookScreen(tester, 'Download');
      await theUserOpensTheDownloadsTab(tester);
      await thePreparingEntryShows(
        tester,
        'Sent to TorBox. Waiting for it to prepare the files.',
      );
      await thePreparingEntrysProgressBarIsIndeterminate(tester);
    });
    testWidgets('''Fetch stopped part way at the provider''', (tester) async {
      await theBookScreenIsOpen(tester, 'LibriVox');
      await getdownloadOfAnswersPreparingWithProviderProgressAndStage(
        tester,
        'LibriVox',
        'TorBox',
        0.936,
        'queued',
      );
      await theUserTapsOnTheBookScreen(tester, 'Download');
      await theUserOpensTheDownloadsTab(tester);
      await thePreparingEntryShows(
        tester,
        'Sent to TorBox. Stopped at 93%: nobody is sharing the rest of the files right now.',
      );
      await thePreparingEntrysProgressBarIsAtPercent(tester, 93);
      await thePreparingEntryOffers(tester, 'Cancel');
      await thePreparingEntryDoesNotOffer(tester, 'Plugin settings');
    });
    testWidgets('''Plugin settings offered after a standstill''', (
      tester,
    ) async {
      await theBookScreenIsOpen(tester, 'LibriVox');
      await getdownloadOfAnswersPreparingWithProviderProgressAndStage(
        tester,
        'LibriVox',
        'TorBox',
        0.936,
        'queued',
      );
      await theUserTapsOnTheBookScreen(tester, 'Download');
      await theUserOpensTheDownloadsTab(tester);
      await secondsPass(tester, 300);
      await thePreparingEntryShows(
        tester,
        'Sent to TorBox. Stopped at 93%: nobody is sharing the rest of the files right now.',
      );
      await thePreparingEntryShows(
        tester,
        'Nothing has changed for a while. You can keep waiting, cancel, or change where LibriVox downloads from in its settings.',
      );
      await thePreparingEntryOffers(tester, 'Cancel');
      await thePreparingEntryOffers(tester, 'Plugin settings');
      await getdownloadOfHasBeenCalledTimes(tester, 'LibriVox', 11);
    });
    testWidgets('''Preparing entry without a provider name''', (tester) async {
      await theBookScreenIsOpen(tester, 'LibriVox');
      await getdownloadOfAnswersPreparingWithNoPreparingDetail(
        tester,
        'LibriVox',
      );
      await theUserTapsOnTheBookScreen(tester, 'Download');
      await theUserOpensTheDownloadsTab(tester);
      await thePreparingEntryShows(
        tester,
        'LibriVox is preparing this download.',
      );
    });
    testWidgets('''Preparing entry updates at each poll''', (tester) async {
      await theBookScreenIsOpen(tester, 'LibriVox');
      await getdownloadOfAnswersPreparingWithProviderAndProgressThenWithProgress(
        tester,
        'LibriVox',
        'Premiumize',
        0.42,
        0.6,
      );
      await theUserTapsOnTheBookScreen(tester, 'Download');
      await theUserOpensTheDownloadsTab(tester);
      await secondsPass(tester, 30);
      await thePreparingEntryShows(
        tester,
        'Sent to Premiumize. Preparing: 60%',
      );
    });
    testWidgets('''Leaving the book screen keeps the entry''', (tester) async {
      await theBookScreenIsOpen(tester, 'LibriVox');
      await getdownloadOfAnswersPreparingWithProviderAndProgress(
        tester,
        'LibriVox',
        'Premiumize',
        0.42,
      );
      await theUserTapsOnTheBookScreen(tester, 'Download');
      await theUserLeavesTheBookScreen(tester);
      await secondsPass(tester, 60);
      await theDownloadsTabListsThePreparingEntryOfTheTitle(tester);
      await getdownloadOfHasBeenCalledTimes(tester, 'LibriVox', 3);
    });
    testWidgets('''Cancel a preparing entry in Downloads''', (tester) async {
      await theBookScreenIsOpen(tester, 'LibriVox');
      await getdownloadOfAnswersPreparingWithProviderAndProgress(
        tester,
        'LibriVox',
        'Premiumize',
        0.42,
      );
      await theUserTapsOnTheBookScreen(tester, 'Download');
      await theUserOpensTheDownloadsTab(tester);
      await theUserTapsOnThePreparingEntry(tester, 'Cancel');
      await theDownloadsTabListsNoEntryForTheTitle(tester);
      await noFurtherGetdownloadCallIsMade(tester);
    });
    testWidgets('''Preparing while offline''', (tester) async {
      await theBookScreenIsOpen(tester, 'LibriVox');
      await getdownloadOfAnswersPreparingWithProviderAndProgress(
        tester,
        'LibriVox',
        'Premiumize',
        0.42,
      );
      await theUserTapsOnTheBookScreen(tester, 'Download');
      await theUserOpensTheDownloadsTab(tester);
      await theDeviceGoesOfflineForSeconds(tester, 60);
      await thePreparingEntryShows(
        tester,
        'Offline. Golpo will check again when you are back online.',
      );
      await getdownloadOfHasBeenCalledTimes(tester, 'LibriVox', 1);
      await theDeviceComesBackOnline(tester);
      await getdownloadOfHasBeenCalledTimes(tester, 'LibriVox', 2);
    });
    testWidgets('''Preparing entry not in notifications''', (tester) async {
      await aDownloadIsPreparingWithProviderAndAnotherTitleIsTransferring(
        tester,
        'LibriVox',
        'Premiumize',
      );
      await theQueuesummaryNotificationIsBuilt(tester);
      await theNotificationNamesOnlyTheTransferringTitle(tester);
      await theNotificationCountsNothingForThePreparingTitle(tester);
      await theNotificationContainsNoProviderName(tester);
    });
  });
}
