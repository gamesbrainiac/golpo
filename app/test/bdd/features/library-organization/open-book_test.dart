// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['library-organization', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_library_has_the_book_at_progress.dart';
import './../../../steps/the_user_taps_the_row_of.dart';
import './../../../steps/the_player_is_asked_to_open_at_its_saved_position.dart';
import './../../../steps/the_library_has_the_book_whose_file_is_missing.dart';
import './../../../steps/the_missingfile_recovery_choices_are_offered.dart';
import './../../../steps/the_player_is_not_opened.dart';

void main() {
  group('''Open a book for listening''', () {
    testWidgets('''Tap a book''', (tester) async {
      await theLibraryHasTheBookAtProgress(tester, 'Dune', 42);
      await theUserTapsTheRowOf(tester, 'Dune');
      await thePlayerIsAskedToOpenAtItsSavedPosition(tester, 'Dune');
    }, tags: ['wip']);
    testWidgets('''Tap a book with missing files''', (tester) async {
      await theLibraryHasTheBookWhoseFileIsMissing(tester, 'Dune');
      await theUserTapsTheRowOf(tester, 'Dune');
      await theMissingfileRecoveryChoicesAreOffered(tester);
      await thePlayerIsNotOpened(tester);
    }, tags: ['wip']);
  });
}
