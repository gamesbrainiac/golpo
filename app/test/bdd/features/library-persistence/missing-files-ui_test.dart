// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['library-persistence', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_books_file_has_been_deleted_outside_the_app.dart';
import './../../../steps/its_row_shows_a_state_and_a_screen_reader_announces_it.dart';
import './../../../steps/the_user_picks_a_replacement_file_for_a_missing_book.dart';
import './../../../steps/the_book_is_reconnected_and_keeps_its_progress_and_metadata.dart';
import './../../../steps/the_user_chooses_to_remove_a_missing_book.dart';
import './../../../steps/its_entry_and_progress_are_deleted.dart';

void main() {
  group('''Recover from missing files, list row and actions''', () {
    testWidgets('''Missing file flagged''', (tester) async {
      await aBooksFileHasBeenDeletedOutsideTheApp(tester);
      await itsRowShowsAStateAndAScreenReaderAnnouncesIt(
        tester,
        'File missing',
      );
    }, tags: ['wip']);
    testWidgets('''Relocate the file''', (tester) async {
      await theUserPicksAReplacementFileForAMissingBook(tester);
      await theBookIsReconnectedAndKeepsItsProgressAndMetadata(tester);
    }, tags: ['wip']);
    testWidgets('''Remove the entry''', (tester) async {
      await theUserChoosesToRemoveAMissingBook(tester);
      await itsEntryAndProgressAreDeleted(tester);
    }, tags: ['wip']);
  });
}
