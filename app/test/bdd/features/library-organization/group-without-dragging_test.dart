// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['library-organization', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_library_holds_in_this_order.dart';
import './../../../steps/the_user_chooses_to_move_to_a_new_folder.dart';
import './../../../steps/the_tiles_are_in_this_order.dart';
import './../../../steps/the_folder_has_in_this_order.dart';
import './../../../steps/a_screen_reader_is_told_that_moved_to_the_new_folder.dart';
import './../../../steps/the_user_selects_the_rows_of_and.dart';
import './../../../steps/the_user_chooses_for_the_selection.dart';
import './../../../steps/the_user_chooses_a_new_folder_and_names_it.dart';
import './../../../steps/selection_mode_is_over.dart';
import './../../../steps/the_dialog_asks_for_a_different_name.dart';
import './../../../steps/the_stored_order_is.dart';

void main() {
  group('''Group without dragging''', () {
    testWidgets('''Move an item to a new folder''', (tester) async {
      await theLibraryHoldsInThisOrder(tester, 'Anna, Dune, Emma');
      await theUserChoosesToMoveToANewFolder(tester, 'Dune', 'Holiday');
      await theTilesAreInThisOrder(tester, 'Anna, Holiday, Emma');
      await theFolderHasInThisOrder(tester, 'Holiday', 'Dune');
      await aScreenReaderIsToldThatMovedToTheNewFolder(
        tester,
        'Dune',
        'Holiday',
      );
    });
    testWidgets('''Move several items to a new folder''', (tester) async {
      await theLibraryHoldsInThisOrder(tester, 'Anna, Dune, Emma, Ulysses');
      await theUserSelectsTheRowsOfAnd(tester, 'Dune', 'Emma', 'Ulysses');
      await theUserChoosesForTheSelection(tester, 'Move');
      await theUserChoosesANewFolderAndNamesIt(tester, 'Holiday');
      await theFolderHasInThisOrder(tester, 'Holiday', 'Dune, Emma, Ulysses');
      await selectionModeIsOver(tester);
    });
    testWidgets('''A taken name for a new folder''', (tester) async {
      await theLibraryHoldsInThisOrder(tester, 'Holiday/, Anna');
      await theUserChoosesToMoveToANewFolder(tester, 'Anna', 'holiday');
      await theDialogAsksForADifferentName(tester);
      await theStoredOrderIs(tester, 'Holiday, Anna');
    });
  });
}
