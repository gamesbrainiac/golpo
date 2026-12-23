// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['downloads', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/the_downloads_tab_shows_an_entry_that_needs_gb_more.dart';
import './../../../steps/a_screen_reader_focuses_the_entry.dart';
import './../../../steps/it_reads_the_shortfall_in_plain_words_such_as.dart';
import './../../../steps/the_downloads_tab_shows_waiting_for_storage.dart';
import './../../../steps/the_user_taps_beside.dart';
import './../../../steps/free_space_is_read_again_and_the_entry_resumes_if_it_now_fits.dart';
import './../../../steps/the_action_is_at_least_points_and_is_spoken_with_the_books_title.dart';
import './../../../steps/a_real_download_pipeline_with_an_entry_waiting_for_storage.dart';
import './../../../steps/space_is_freed_without_a_platform_announcement_and_the_recheck_interval_passes.dart';
import './../../../steps/the_entry_leaves_waiting_by_itself_and_the_timer_stops_once_no_entry_waits_for_storage.dart';
import './../../../steps/the_downloads_tab_is_shown_again_or_the_app_returns_to_the_foreground.dart';
import './../../../steps/free_space_is_read_again_and_the_footers_figure_and_any_waiting_entry_follow_it.dart';

void main() {
  group('''Storage checks screen''', () {
    testWidgets('''Storage message is accessible''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theDownloadsTabShowsAnEntryThatNeedsGbMore(tester, 1.2);
      await aScreenReaderFocusesTheEntry(tester);
      await itReadsTheShortfallInPlainWordsSuchAs(
        tester,
        'Needs 1.2 gigabytes more',
      );
    });
    testWidgets('''Try again for an entry waiting for storage''', (
      tester,
    ) async {
      await theDownloadsTabShowsWaitingForStorage(tester, 'Dracula');
      await theUserTapsBeside(tester, 'Try again', 'Manage storage');
      await freeSpaceIsReadAgainAndTheEntryResumesIfItNowFits(tester);
      await theActionIsAtLeastPointsAndIsSpokenWithTheBooksTitle(tester, 48);
    }, tags: ['SRD-341']);
    testWidgets('''Waiting for storage is rechecked on a timer''', (
      tester,
    ) async {
      await aRealDownloadPipelineWithAnEntryWaitingForStorage(tester);
      await spaceIsFreedWithoutAPlatformAnnouncementAndTheRecheckIntervalPasses(
        tester,
      );
      await theEntryLeavesWaitingByItselfAndTheTimerStopsOnceNoEntryWaitsForStorage(
        tester,
      );
    }, tags: ['SRD-341']);
    testWidgets('''Free space is read again when the tab is shown''', (
      tester,
    ) async {
      await theDownloadsTabShowsWaitingForStorage(tester, 'Dracula');
      await theDownloadsTabIsShownAgainOrTheAppReturnsToTheForeground(tester);
      await freeSpaceIsReadAgainAndTheFootersFigureAndAnyWaitingEntryFollowIt(
        tester,
      );
    }, tags: ['SRD-341']);
  });
}
