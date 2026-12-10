// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['bookmarks', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_book_with_two_manual_and_three_automatic_bookmarks.dart';
import './../../../steps/the_user_opens_bookmarks.dart';
import './../../../steps/both_groups_are_shown_with_their_items.dart';
import './../../../steps/a_book_without_bookmarks.dart';
import './../../../steps/an_empty_state_explains_how_to_add_one.dart';
import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/a_row_is_focused.dart';
import './../../../steps/it_reads_the_note_chapter_and_time_with_at_least_point_targets.dart';
import './../../../steps/a_book_is_playing.dart';
import './../../../steps/the_user_taps_a_bookmark_at2000.dart';
import './../../../steps/playback_continues_from2000.dart';
import './../../../steps/a_bookmark_beyond_the_current_book_duration_after_a_file_change.dart';
import './../../../steps/the_user_taps_it.dart';
import './../../../steps/the_position_is_clamped_to_the_end_and_the_user_is_told.dart';

void main() {
  group('''Bookmark list and jump''', () {
    testWidgets('''Show the list''', (tester) async {
      await aBookWithTwoManualAndThreeAutomaticBookmarks(tester);
      await theUserOpensBookmarks(tester);
      await bothGroupsAreShownWithTheirItems(tester);
    }, tags: ['wip']);
    testWidgets('''Empty state''', (tester) async {
      await aBookWithoutBookmarks(tester);
      await theUserOpensBookmarks(tester);
      await anEmptyStateExplainsHowToAddOne(tester);
    }, tags: ['wip']);
    testWidgets('''Accessible rows''', (tester) async {
      await aScreenReaderIsOn(tester);
      await aRowIsFocused(tester);
      await itReadsTheNoteChapterAndTimeWithAtLeastPointTargets(tester, 44);
    }, tags: ['wip']);
    testWidgets('''Jump while playing''', (tester) async {
      await aBookIsPlaying(tester);
      await theUserTapsABookmarkAt2000(tester);
      await playbackContinuesFrom2000(tester);
    }, tags: ['wip']);
    testWidgets('''Bookmark beyond the book''', (tester) async {
      await aBookmarkBeyondTheCurrentBookDurationAfterAFileChange(tester);
      await theUserTapsIt(tester);
      await thePositionIsClampedToTheEndAndTheUserIsTold(tester);
    }, tags: ['wip']);
  });
}
