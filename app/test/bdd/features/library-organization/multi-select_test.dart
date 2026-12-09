// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['library-organization', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_library_has_the_book.dart';
import './../../../steps/the_user_longpresses_the_row_of.dart';
import './../../../steps/selection_mode_is_active_with_selected.dart';
import './../../../steps/the_selection_count_is_shown.dart';
import './../../../steps/the_library_has_the_books_and_at_progress.dart';
import './../../../steps/the_user_selects_the_rows_of_and.dart';
import './../../../steps/the_user_chooses_for_the_selection.dart';
import './../../../steps/the_row_of_shows_the_text.dart';
import './../../../steps/a_screen_reader_focuses_the_row_of.dart';
import './../../../steps/the_screen_reader_announces_for_the_row_of.dart';
import './../../../steps/the_row_of_exposes_a_select_action.dart';

void main() {
  group('''Multi-select actions''', () {
    testWidgets('''Enter selection mode''', (tester) async {
      await theLibraryHasTheBook(tester, 'Dune');
      await theUserLongpressesTheRowOf(tester, 'Dune');
      await selectionModeIsActiveWithSelected(tester, 'Dune');
      await theSelectionCountIsShown(tester, 1);
    }, tags: ['wip']);
    testWidgets('''Bulk mark finished''', (tester) async {
      await theLibraryHasTheBooksAndAtProgress(
        tester,
        'Dune',
        'Emma',
        'Ulysses',
        10,
      );
      await theUserSelectsTheRowsOfAnd(tester, 'Dune', 'Emma', 'Ulysses');
      await theUserChoosesForTheSelection(tester, 'Mark finished');
      await theRowOfShowsTheText(tester, 'Dune', '100%');
      await theRowOfShowsTheText(tester, 'Emma', '100%');
      await theRowOfShowsTheText(tester, 'Ulysses', '100%');
    }, tags: ['wip']);
    testWidgets('''Selection accessibility''', (tester) async {
      await theLibraryHasTheBook(tester, 'Dune');
      await selectionModeIsActiveWithSelected(tester, 'Dune');
      await aScreenReaderFocusesTheRowOf(tester, 'Dune');
      await theScreenReaderAnnouncesForTheRowOf(tester, 'selected', 'Dune');
      await theRowOfExposesASelectAction(tester, 'Dune');
    }, tags: ['wip']);
  });
}
