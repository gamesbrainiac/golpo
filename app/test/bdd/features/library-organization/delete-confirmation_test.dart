// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['library-organization', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_library_has_a_folder_containing_books.dart';
import './../../../steps/the_user_chooses_delete_for_the_folder.dart';
import './../../../steps/the_confirmation_states_that_books_are_affected.dart';
import './../../../steps/nothing_has_been_removed_yet.dart';
import './../../../steps/the_library_has_the_book.dart';
import './../../../steps/the_user_chooses_delete_for_and_dismisses_the_confirmation.dart';
import './../../../steps/the_row_of_is_still_listed.dart';

void main() {
  group('''Delete confirmation''', () {
    testWidgets('''Delete a folder''', (tester) async {
      await theLibraryHasAFolderContainingBooks(tester, 'Sci-fi', 3);
      await theUserChoosesDeleteForTheFolder(tester, 'Sci-fi');
      await theConfirmationStatesThatBooksAreAffected(tester, 3);
      await nothingHasBeenRemovedYet(tester);
    }, tags: ['wip']);
    testWidgets('''Cancel''', (tester) async {
      await theLibraryHasTheBook(tester, 'Dune');
      await theUserChoosesDeleteForAndDismissesTheConfirmation(tester, 'Dune');
      await theRowOfIsStillListed(tester, 'Dune');
    }, tags: ['wip']);
  });
}
