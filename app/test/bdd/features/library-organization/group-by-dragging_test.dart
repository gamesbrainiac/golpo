// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['library-organization', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_library_holds_in_this_order.dart';
import './../../../steps/the_user_drags_the_tile_of_onto_the_middle_of_the_tile_of.dart';
import './../../../steps/the_tiles_are_in_this_order.dart';
import './../../../steps/the_folder_has_in_this_order.dart';
import './../../../steps/i_see_the_message.dart';
import './../../../steps/the_user_holds_the_tile_of_over_the_middle_of_the_tile_of.dart';
import './../../../steps/the_tile_under_the_finger_says.dart';
import './../../../steps/the_user_moves_it_over_the_middle_of_the_tile_of.dart';
import './../../../steps/the_user_moves_it_over_the_gap_before_the_tile_of.dart';
import './../../../steps/a_line_shows_in_the_gap_and_no_tile_says_anything.dart';
import './../../../steps/the_folder_already_has.dart';
import './../../../steps/a_message_says_that_moved_to.dart';
import './../../../steps/the_user_drags_the_tile_of_into_the_gap_before_the_tile_of.dart';
import './../../../steps/the_stored_order_is.dart';
import './../../../steps/the_sort_is.dart';
import './../../../steps/the_user_holds_the_tile_of_over_the_gap_before_the_tile_of.dart';
import './../../../steps/no_line_shows_in_the_gap_and_no_tile_says_anything.dart';
import './../../../steps/the_user_lets_go.dart';
import './../../../steps/a_message_says_that_a_folder_is_there_already.dart';
import './../../../steps/the_user_taps.dart';
import './../../../steps/the_user_longpresses_the_row_of.dart';
import './../../../steps/selection_mode_is_active_with_selected.dart';
import './../../../steps/the_folder_holds_and_was_played_last.dart';
import './../../../steps/the_library_also_holds_in_this_order.dart';
import './../../../steps/the_library_holds_and_was_played_last.dart';
import './../../../steps/the_user_selects_the_filter.dart';

void main() {
  group('''Group by dragging''', () {
    testWidgets('''Group two books''', (tester) async {
      await theLibraryHoldsInThisOrder(tester, 'Anna, Dune, Emma');
      await theUserDragsTheTileOfOntoTheMiddleOfTheTileOf(
        tester,
        'Emma',
        'Anna',
      );
      await theTilesAreInThisOrder(tester, 'New folder, Dune');
      await theFolderHasInThisOrder(tester, 'New folder', 'Anna, Emma');
      await iSeeTheMessage(tester, 'Emma and Anna grouped');
    });
    testWidgets('''The shelf says what letting go will do''', (tester) async {
      await theLibraryHoldsInThisOrder(tester, 'Sci-fi/, Anna, Dune, Emma');
      await theUserHoldsTheTileOfOverTheMiddleOfTheTileOf(
        tester,
        'Emma',
        'Anna',
      );
      await theTileUnderTheFingerSays(tester, 'Group these two');
      await theUserMovesItOverTheMiddleOfTheTileOf(tester, 'Sci-fi');
      await theTileUnderTheFingerSays(tester, 'Add to Sci-fi');
      await theUserMovesItOverTheGapBeforeTheTileOf(tester, 'Anna');
      await aLineShowsInTheGapAndNoTileSaysAnything(tester);
    });
    testWidgets('''Add a book to a folder''', (tester) async {
      await theLibraryHoldsInThisOrder(tester, 'Sci-fi/, Anna, Dune');
      await theFolderAlreadyHas(tester, 'Sci-fi', 'Ulysses');
      await theUserDragsTheTileOfOntoTheMiddleOfTheTileOf(
        tester,
        'Dune',
        'Sci-fi',
      );
      await theTilesAreInThisOrder(tester, 'Sci-fi, Anna');
      await theFolderHasInThisOrder(tester, 'Sci-fi', 'Ulysses, Dune');
      await aMessageSaysThatMovedTo(tester, 'Dune', 'Sci-fi');
    });
    testWidgets('''Add a folder to a folder''', (tester) async {
      await theLibraryHoldsInThisOrder(tester, 'Sci-fi/, Series/, Anna');
      await theFolderAlreadyHas(tester, 'Sci-fi', 'Ulysses');
      await theUserDragsTheTileOfOntoTheMiddleOfTheTileOf(
        tester,
        'Sci-fi',
        'Series',
      );
      await theTilesAreInThisOrder(tester, 'Series, Anna');
      await theFolderHasInThisOrder(tester, 'Series', 'Sci-fi');
      await theFolderHasInThisOrder(tester, 'Sci-fi', 'Ulysses');
    });
    testWidgets('''Group a folder with a book''', (tester) async {
      await theLibraryHoldsInThisOrder(tester, 'Sci-fi/, Anna, Dune');
      await theUserDragsTheTileOfOntoTheMiddleOfTheTileOf(
        tester,
        'Sci-fi',
        'Dune',
      );
      await theTilesAreInThisOrder(tester, 'Anna, New folder');
      await theFolderHasInThisOrder(tester, 'New folder', 'Dune, Sci-fi');
    });
    testWidgets('''The gap reorders and the middle groups''', (tester) async {
      await theLibraryHoldsInThisOrder(tester, 'Anna, Dune, Emma');
      await theUserDragsTheTileOfIntoTheGapBeforeTheTileOf(
        tester,
        'Emma',
        'Anna',
      );
      await theTilesAreInThisOrder(tester, 'Emma, Anna, Dune');
      await theStoredOrderIs(tester, 'Emma, Anna, Dune');
    });
    testWidgets('''Only grouping in another sort order''', (tester) async {
      await theLibraryHoldsInThisOrder(tester, 'Emma, Dune, Anna');
      await theSortIs(tester, 'title');
      await theUserHoldsTheTileOfOverTheGapBeforeTheTileOf(
        tester,
        'Emma',
        'Anna',
      );
      await noLineShowsInTheGapAndNoTileSaysAnything(tester);
      await theUserLetsGo(tester);
      await theStoredOrderIs(tester, 'Emma, Dune, Anna');
    });
    testWidgets('''The name of a new folder is taken''', (tester) async {
      await theLibraryHoldsInThisOrder(tester, 'New folder/, Anna, Dune');
      await theUserDragsTheTileOfOntoTheMiddleOfTheTileOf(
        tester,
        'Dune',
        'Anna',
      );
      await theTilesAreInThisOrder(tester, 'New folder, New folder 2');
    });
    testWidgets('''Refused because of a folder name''', (tester) async {
      await theLibraryHoldsInThisOrder(tester, 'Series/, Classics/');
      await theFolderAlreadyHas(tester, 'Series', 'Classics/');
      await theUserDragsTheTileOfOntoTheMiddleOfTheTileOf(
        tester,
        'Classics',
        'Series',
      );
      await aMessageSaysThatAFolderIsThereAlready(tester, 'Classics');
      await theTilesAreInThisOrder(tester, 'Series, Classics');
    });
    testWidgets('''Undo a grouping''', (tester) async {
      await theLibraryHoldsInThisOrder(tester, 'Anna, Dune, Emma');
      await theUserDragsTheTileOfOntoTheMiddleOfTheTileOf(
        tester,
        'Emma',
        'Anna',
      );
      await theUserTaps(tester, 'Undo');
      await theTilesAreInThisOrder(tester, 'Anna, Dune, Emma');
      await theStoredOrderIs(tester, 'Anna, Dune, Emma');
    });
    testWidgets('''Hold without moving''', (tester) async {
      await theLibraryHoldsInThisOrder(tester, 'Anna, Dune');
      await theUserLongpressesTheRowOf(tester, 'Anna');
      await selectionModeIsActiveWithSelected(tester, 'Anna');
      await theStoredOrderIs(tester, 'Anna, Dune');
    });
    testWidgets('''Drop on the highlighted tile''', (tester) async {
      await theFolderHoldsAndWasPlayedLast(
        tester,
        'Sci-fi',
        'Dune, Emma',
        'Dune',
      );
      await theLibraryAlsoHoldsInThisOrder(tester, 'Anna, Walden');
      await theUserDragsTheTileOfOntoTheMiddleOfTheTileOf(
        tester,
        'Anna',
        'Dune',
      );
      await theTilesAreInThisOrder(tester, 'Dune, Sci-fi, New folder, Walden');
      await theFolderHasInThisOrder(tester, 'New folder', 'Dune, Anna');
      await theFolderHasInThisOrder(tester, 'Sci-fi', 'Emma');
    });
    testWidgets('''Drag the highlighted tile''', (tester) async {
      await theLibraryHoldsAndWasPlayedLast(
        tester,
        'Sci-fi/, Anna, Dune',
        'Dune',
      );
      await theUserDragsTheTileOfOntoTheMiddleOfTheTileOf(
        tester,
        'Dune',
        'Sci-fi',
      );
      await theTilesAreInThisOrder(tester, 'Dune, Sci-fi, Anna');
      await theFolderHasInThisOrder(tester, 'Sci-fi', 'Dune');
    });
    testWidgets('''No dragging in filter results''', (tester) async {
      await theLibraryHoldsInThisOrder(tester, 'Anna, Dune');
      await theUserSelectsTheFilter(tester, 'Not started');
      await theUserHoldsTheTileOfOverTheMiddleOfTheTileOf(
        tester,
        'Dune',
        'Anna',
      );
      await noLineShowsInTheGapAndNoTileSaysAnything(tester);
      await theUserLetsGo(tester);
      await theStoredOrderIs(tester, 'Anna, Dune');
    });
  });
}
