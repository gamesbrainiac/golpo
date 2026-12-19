// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['companion-texts', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_search_tab_shows_the_text_result_from_and_the_library_holds_and.dart';
import './../../../steps/the_user_taps_the_text_result.dart';
import './../../../steps/a_sheet_lists_the_library_audiobooks_with_first.dart';
import './../../../steps/each_row_has_the_action.dart';
import './../../../steps/the_search_tab_shows_the_text_result_from_and_the_library_has_no_audiobooks.dart';
import './../../../steps/the_sheet_explains_that_a_text_needs_an_audiobook_to_link_to.dart';
import './../../../steps/the_sheet_offers_no_download.dart';
import './../../../steps/the_search_tab_shows_the_text_result_from_and_the_library_holds_linked_to_a_text.dart';
import './../../../steps/the_user_taps_the_text_result_and_links_it_to.dart';
import './../../../steps/the_replace_confirmation_is_shown.dart';
import './../../../steps/nothing_is_downloaded_before_the_user_confirms.dart';

void main() {
  group('''Texts in unified search screen''', () {
    testWidgets('''Choose an audiobook''', (tester) async {
      await theSearchTabShowsTheTextResultFromAndTheLibraryHoldsAnd(
        tester,
        'Dracula',
        'Project Gutenberg',
        'Dracula',
        'Dune',
      );
      await theUserTapsTheTextResult(tester, 'Dracula');
      await aSheetListsTheLibraryAudiobooksWithFirst(tester, 'Dracula');
      await eachRowHasTheAction(tester, 'Link to this book');
    }, tags: ['wip']);
    testWidgets('''Empty library''', (tester) async {
      await theSearchTabShowsTheTextResultFromAndTheLibraryHasNoAudiobooks(
        tester,
        'Dracula',
        'Project Gutenberg',
      );
      await theUserTapsTheTextResult(tester, 'Dracula');
      await theSheetExplainsThatATextNeedsAnAudiobookToLinkTo(tester);
      await theSheetOffersNoDownload(tester);
    }, tags: ['wip']);
    testWidgets('''Book already has a text''', (tester) async {
      await theSearchTabShowsTheTextResultFromAndTheLibraryHoldsLinkedToAText(
        tester,
        'Dracula',
        'Project Gutenberg',
        'Dracula',
      );
      await theUserTapsTheTextResultAndLinksItTo(tester, 'Dracula', 'Dracula');
      await theReplaceConfirmationIsShown(tester);
      await nothingIsDownloadedBeforeTheUserConfirms(tester);
    }, tags: ['wip']);
  });
}
