// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['downloads', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_downloads_tab_shows_at_percent_of_mb_with_a_steady_rate.dart';
import './../../../steps/the_downloads_tab_is_displayed.dart';
import './../../../steps/the_row_shows_a_progress_bar_and.dart';
import './../../../steps/the_downloads_tab_shows_with_less_than_seconds_of_transfer_measured.dart';
import './../../../steps/the_row_shows_instead_of_a_time.dart';
import './../../../steps/a_book_is_added_to_the_library.dart';
import './../../../steps/the_book_is_in_finished_with.dart';
import './../../../steps/it_can_be_removed_from_the_list_without_deleting_the_book.dart';
import './../../../steps/nothing_has_been_downloaded.dart';
import './../../../steps/the_empty_state_explains_how_to_find_books_in_search.dart';
import './../../../steps/bytes_arrive_continuously_for.dart';
import './../../../steps/the_visible_progress_updates_at_most_times_per_second.dart';

void main() {
  group('''Downloads tab content''', () {
    testWidgets('''Active entry details''', (tester) async {
      await theDownloadsTabShowsAtPercentOfMbWithASteadyRate(
        tester,
        'Dracula',
        42,
        300,
      );
      await theDownloadsTabIsDisplayed(tester);
      await theRowShowsAProgressBarAnd(
        tester,
        '126 MB of 300 MB',
        '12 min left',
      );
    }, tags: ['wip']);
    testWidgets('''Time left is not guessed early''', (tester) async {
      await theDownloadsTabShowsWithLessThanSecondsOfTransferMeasured(
        tester,
        'Dracula',
        10,
      );
      await theDownloadsTabIsDisplayed(tester);
      await theRowShowsInsteadOfATime(tester, 'Calculating');
    }, tags: ['wip']);
    testWidgets('''Finished history''', (tester) async {
      await aBookIsAddedToTheLibrary(tester);
      await theDownloadsTabIsDisplayed(tester);
      await theBookIsInFinishedWith(tester, 'Added to library');
      await itCanBeRemovedFromTheListWithoutDeletingTheBook(tester);
    }, tags: ['wip']);
    testWidgets('''Empty tab''', (tester) async {
      await nothingHasBeenDownloaded(tester);
      await theDownloadsTabIsDisplayed(tester);
      await theEmptyStateExplainsHowToFindBooksInSearch(tester);
    }, tags: ['wip']);
    testWidgets('''Progress updates are throttled''', (tester) async {
      await bytesArriveContinuouslyFor(tester, 'Dracula');
      await theDownloadsTabIsDisplayed(tester);
      await theVisibleProgressUpdatesAtMostTimesPerSecond(tester, 2);
    }, tags: ['wip']);
  });
}
