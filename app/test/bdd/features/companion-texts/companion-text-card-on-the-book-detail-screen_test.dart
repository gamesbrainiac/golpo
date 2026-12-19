// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['companion-texts', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_book_detail_screen_of_the_library_book_has_no_linked_text.dart';
import './../../../steps/the_book_detail_screen_opens.dart';
import './../../../steps/the_card_shows_and_and_no_read_action.dart';
import './../../../steps/the_book_detail_screen_of_the_library_book_is_linked_to_the_epub_of_from_with_of_chapters_matched.dart';
import './../../../steps/the_card_shows_the_title_and_read_change_and_unlink.dart';
import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/a_screen_reader_focuses_the_linked_card.dart';
import './../../../steps/it_reads_as_one_sentence.dart';
import './../../../steps/each_card_action_is_a_separate_target_of_at_least_points_with_a_label_naming.dart';

void main() {
  group('''Companion text card on the book detail screen''', () {
    testWidgets('''Unlinked card''', (tester) async {
      await theBookDetailScreenOfTheLibraryBookHasNoLinkedText(
        tester,
        'Dracula',
      );
      await theBookDetailScreenOpens(tester);
      await theCardShowsAndAndNoReadAction(tester, 'Find a text', 'Add a file');
    }, tags: ['wip']);
    testWidgets('''Linked card''', (tester) async {
      await theBookDetailScreenOfTheLibraryBookIsLinkedToTheEpubOfFromWithOfChaptersMatched(
        tester,
        'Dracula',
        'Dracula',
        '1.1 MB',
        'Project Gutenberg',
        24,
        24,
      );
      await theBookDetailScreenOpens(tester);
      await theCardShowsTheTitleAndReadChangeAndUnlink(
        tester,
        'Dracula',
        'Project Gutenberg',
        '1.1 MB',
        '24 of 24 audio chapters matched',
      );
    }, tags: ['wip']);
    testWidgets('''Card is accessible''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theBookDetailScreenOfTheLibraryBookIsLinkedToTheEpubOfFromWithOfChaptersMatched(
        tester,
        'Dracula',
        'Dracula',
        '1.1 MB',
        'Project Gutenberg',
        24,
        24,
      );
      await aScreenReaderFocusesTheLinkedCard(tester);
      await itReadsAsOneSentence(
        tester,
        'Dracula, Project Gutenberg, 1.1 MB, 24 of 24 audio chapters matched',
      );
      await eachCardActionIsASeparateTargetOfAtLeastPointsWithALabelNaming(
        tester,
        44,
        'Dracula',
      );
    }, tags: ['wip']);
  });
}
