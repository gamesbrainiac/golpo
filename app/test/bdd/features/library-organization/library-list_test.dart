// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['library-organization', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_library_has_the_book_by_from_the_source_at_progress.dart';
import './../../../steps/the_library_is_shown.dart';
import './../../../steps/the_row_of_shows_the_cover.dart';
import './../../../steps/the_row_of_shows_the_text.dart';
import './../../../steps/the_library_has_the_book_in_a_column_too_narrow_for_its_title_on_one_line.dart';
import './../../../steps/the_title_of_is_shown_in_full_on_more_than_one_line.dart';
import './../../../steps/the_row_of_is_as_high_as_its_title_needs.dart';
import './../../../steps/the_library_has_a_book_without_a_cover_image.dart';
import './../../../steps/the_row_of_shows_a_typographic_cover_with_the_initials_in_the_theme_colours.dart';
import './../../../steps/the_library_has_a_folder_containing_books.dart';
import './../../../steps/the_row_of_the_folder_shows_the_folder_name.dart';
import './../../../steps/the_row_of_the_folder_shows_the_item_count.dart';
import './../../../steps/the_folder_holds_in_this_order.dart';
import './../../../steps/the_library_is_opened.dart';
import './../../../steps/the_tile_of_the_folder_shows_a_folder_symbol_and_the_covers_of.dart';
import './../../../steps/the_library_has_an_empty_folder.dart';
import './../../../steps/the_tile_of_the_folder_shows_the_plain_folder_symbol.dart';
import './../../../steps/the_system_text_scale_is.dart';
import './../../../steps/a_screen_reader_focuses_the_row_of.dart';
import './../../../steps/the_screen_reader_reads_the_title_author_progress_and_source_of.dart';
import './../../../steps/the_row_of_is_at_least_points_high.dart';
import './../../../steps/the_library_list_lays_out_without_clipping_or_overlap.dart';

void main() {
  group('''Library list of books and folders''', () {
    testWidgets('''Book row content''', (tester) async {
      await theLibraryHasTheBookByFromTheSourceAtProgress(
        tester,
        'Dune',
        'Frank Herbert',
        'local',
        42,
      );
      await theLibraryIsShown(tester);
      await theRowOfShowsTheCover(tester, 'Dune');
      await theRowOfShowsTheText(tester, 'Dune', 'Dune');
      await theRowOfShowsTheText(tester, 'Dune', 'Frank Herbert');
      await theRowOfShowsTheText(tester, 'Dune', 'local');
      await theRowOfShowsTheText(tester, 'Dune', '42%');
    });
    testWidgets('''A long title is shown in full''', (tester) async {
      await theLibraryHasTheBookInAColumnTooNarrowForItsTitleOnOneLine(
        tester,
        'Around the World in Eighty Days',
      );
      await theLibraryIsShown(tester);
      await theTitleOfIsShownInFullOnMoreThanOneLine(
        tester,
        'Around the World in Eighty Days',
      );
      await theRowOfIsAsHighAsItsTitleNeeds(
        tester,
        'Around the World in Eighty Days',
      );
    });
    testWidgets('''Fallback cover''', (tester) async {
      await theLibraryHasABookWithoutACoverImage(tester, 'Dune');
      await theLibraryIsShown(tester);
      await theRowOfShowsATypographicCoverWithTheInitialsInTheThemeColours(
        tester,
        'Dune',
        'D',
      );
    });
    testWidgets('''Folder row''', (tester) async {
      await theLibraryHasAFolderContainingBooks(tester, 'Sci-fi', 4);
      await theLibraryIsShown(tester);
      await theRowOfTheFolderShowsTheFolderName(tester, 'Sci-fi');
      await theRowOfTheFolderShowsTheItemCount(tester, 'Sci-fi', 4);
    });
    testWidgets('''Folder tile shows what is in it''', (tester) async {
      await theFolderHoldsInThisOrder(
        tester,
        'Sci-fi',
        'Classics/, Dune, Emma, Ulysses, Walden',
      );
      await theLibraryIsOpened(tester);
      await theTileOfTheFolderShowsAFolderSymbolAndTheCoversOf(
        tester,
        'Sci-fi',
        'Dune, Emma, Ulysses',
      );
    });
    testWidgets('''Empty folder tile''', (tester) async {
      await theLibraryHasAnEmptyFolder(tester, 'Sci-fi');
      await theLibraryIsOpened(tester);
      await theTileOfTheFolderShowsThePlainFolderSymbol(tester, 'Sci-fi');
    });
    testWidgets('''Row accessibility''', (tester) async {
      await theLibraryHasTheBookByFromTheSourceAtProgress(
        tester,
        'Dune',
        'Frank Herbert',
        'local',
        42,
      );
      await theSystemTextScaleIs(tester, 200);
      await aScreenReaderFocusesTheRowOf(tester, 'Dune');
      await theScreenReaderReadsTheTitleAuthorProgressAndSourceOf(
        tester,
        'Dune',
      );
      await theRowOfIsAtLeastPointsHigh(tester, 'Dune', 44);
      await theLibraryListLaysOutWithoutClippingOrOverlap(tester);
    });
  });
}
