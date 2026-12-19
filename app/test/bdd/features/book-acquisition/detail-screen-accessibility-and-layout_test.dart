// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['book-acquisition', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/the_book_detail_screen_of_from_is_open_with_a_narrator_chapters_a_description_and_a_length_of_hours.dart';
import './../../../steps/a_screen_reader_traverses_the_book_detail_screen.dart';
import './../../../steps/it_reads_title_authors_narrator_length_size_balance_actions_and_description_in_that_order.dart';
import './../../../steps/the_book_detail_screen_of_from_is_open_with_a_balance_of_credits.dart';
import './../../../steps/a_download_of_is_enqueued_from_the_screen.dart';
import './../../../steps/a_polite_announcement_reads.dart';
import './../../../steps/focus_does_not_move.dart';
import './../../../steps/the_system_text_scale_is.dart';
import './../../../steps/the_book_detail_screen_of_from_is_open_with_a_description_of_characters.dart';
import './../../../steps/the_primary_action_is_reachable_without_scrolling_to_the_end.dart';

void main() {
  group('''Detail screen accessibility and layout''', () {
    testWidgets('''Reading order''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theBookDetailScreenOfFromIsOpenWithANarratorChaptersADescriptionAndALengthOfHours(
        tester,
        'Dracula',
        'Mock Store',
        'Alex Clarke',
        24,
        12,
      );
      await aScreenReaderTraversesTheBookDetailScreen(tester);
      await itReadsTitleAuthorsNarratorLengthSizeBalanceActionsAndDescriptionInThatOrder(
        tester,
      );
    }, tags: ['wip']);
    testWidgets('''State change announced''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theBookDetailScreenOfFromIsOpenWithABalanceOfCredits(
        tester,
        'Dracula',
        'Mock Store',
        3,
      );
      await aDownloadOfIsEnqueuedFromTheScreen(tester, 'Dracula');
      await aPoliteAnnouncementReads(tester, 'Added to downloads');
      await focusDoesNotMove(tester);
    }, tags: ['wip']);
    testWidgets('''Sticky action reachable''', (tester) async {
      await theSystemTextScaleIs(tester, 200);
      await theBookDetailScreenOfFromIsOpenWithADescriptionOfCharacters(
        tester,
        'Dracula',
        'Mock Store',
        5000,
      );
      await thePrimaryActionIsReachableWithoutScrollingToTheEnd(
        tester,
        'Use 1 credit',
      );
    }, tags: ['wip']);
  });
}
