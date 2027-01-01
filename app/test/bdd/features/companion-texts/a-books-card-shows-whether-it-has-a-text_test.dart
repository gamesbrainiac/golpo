// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['companion-texts', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_library_has_the_book_with_a_linked_text.dart';
import './../../../steps/the_library_is_shown.dart';
import './../../../steps/the_card_of_shows_the_text_symbol_at_the_top_end_corner_of_its_cover.dart';
import './../../../steps/the_library_has_the_book.dart';
import './../../../steps/the_card_of_shows_no_text_symbol.dart';
import './../../../steps/a_text_is_linked_to.dart';
import './../../../steps/the_text_of_is_unlinked.dart';
import './../../../steps/the_library_has_a_folder_containing_books_with_linked_texts.dart';
import './../../../steps/the_card_of_the_folder_shows_no_text_symbol.dart';
import './../../../steps/the_library_has_the_book_by_with_a_linked_text.dart';
import './../../../steps/a_screen_reader_focuses_the_card_of.dart';
import './../../../steps/the_label_of_the_card_reads.dart';
import './../../../steps/the_text_symbol_is_not_a_node_of_its_own.dart';
import './../../../steps/a_phone_points_wide_at_text_scale.dart';
import './../../../steps/the_text_symbol_is_points_wide_and_high_points_from_the_top_and_end_edges_of_the_cover.dart';

void main() {
  group('''A book's card shows whether it has a text''', () {
    testWidgets('''Card of a book with a text''', (tester) async {
      await theLibraryHasTheBookWithALinkedText(tester, 'Dracula');
      await theLibraryIsShown(tester);
      await theCardOfShowsTheTextSymbolAtTheTopEndCornerOfItsCover(
        tester,
        'Dracula',
      );
    });
    testWidgets('''Card of a book without a text''', (tester) async {
      await theLibraryHasTheBook(tester, 'Dune');
      await theLibraryIsShown(tester);
      await theCardOfShowsNoTextSymbol(tester, 'Dune');
    });
    testWidgets('''Linking and unlinking change the card''', (tester) async {
      await theLibraryHasTheBook(tester, 'Dune');
      await theLibraryIsShown(tester);
      await aTextIsLinkedTo(tester, 'Dune');
      await theCardOfShowsTheTextSymbolAtTheTopEndCornerOfItsCover(
        tester,
        'Dune',
      );
      await theTextOfIsUnlinked(tester, 'Dune');
      await theCardOfShowsNoTextSymbol(tester, 'Dune');
    });
    testWidgets('''Folders show no text symbol''', (tester) async {
      await theLibraryHasAFolderContainingBooksWithLinkedTexts(
        tester,
        'Sci-fi',
        2,
      );
      await theLibraryIsShown(tester);
      await theCardOfTheFolderShowsNoTextSymbol(tester, 'Sci-fi');
    });
    testWidgets('''Text symbol is spoken''', (tester) async {
      await theLibraryHasTheBookByWithALinkedText(
        tester,
        'Dracula',
        'Bram Stoker',
      );
      await aScreenReaderFocusesTheCardOf(tester, 'Dracula');
      await theLabelOfTheCardReads(
        tester,
        'Dracula, Bram Stoker, local, has a text, not started',
      );
      await theTextSymbolIsNotANodeOfItsOwn(tester);
    });
    testWidgets('''Text symbol at large text size''', (tester) async {
      await aPhonePointsWideAtTextScale(tester, 390, 200);
      await theLibraryHasTheBookWithALinkedText(tester, 'Dracula');
      await theLibraryIsShown(tester);
      await theTextSymbolIsPointsWideAndHighPointsFromTheTopAndEndEdgesOfTheCover(
        tester,
        32,
        8,
      );
    });
  });
}
