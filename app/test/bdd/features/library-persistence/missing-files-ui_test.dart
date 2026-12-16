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
import './../../../steps/the_library_has_the_linked_book_whose_file_is_missing.dart';
import './../../../steps/the_user_chooses_for_and_picks_the_file_at_its_new_place.dart';
import './../../../steps/links_the_picked_file_and_keeps_its_progress_and_metadata.dart';
import './../../../steps/the_access_to_the_old_place_of_is_released.dart';
import './../../../steps/the_user_picks_the_file_for_and_its_access_grant_is_still_being_checked.dart';
import './../../../steps/a_dialog_with_cancel_is_on_screen.dart';
import './../../../steps/cancelling_links_nothing_and_releases_the_grant.dart';

void main() {
  group('''Recover from missing files, list row and actions''', () {
    testWidgets('''Missing file flagged''', (tester) async {
      await aBooksFileHasBeenDeletedOutsideTheApp(tester);
      await itsRowShowsAStateAndAScreenReaderAnnouncesIt(
        tester,
        'File missing',
      );
    });
    testWidgets('''Relocate the file''', (tester) async {
      await theUserPicksAReplacementFileForAMissingBook(tester);
      await theBookIsReconnectedAndKeepsItsProgressAndMetadata(tester);
    });
    testWidgets('''Remove the entry''', (tester) async {
      await theUserChoosesToRemoveAMissingBook(tester);
      await itsEntryAndProgressAreDeleted(tester);
    });
    testWidgets('''Find a linked file again''', (tester) async {
      await theLibraryHasTheLinkedBookWhoseFileIsMissing(tester, 'Dune');
      await theUserChoosesForAndPicksTheFileAtItsNewPlace(
        tester,
        'Find the file',
        'Dune',
      );
      await linksThePickedFileAndKeepsItsProgressAndMetadata(tester, 'Dune');
      await theAccessToTheOldPlaceOfIsReleased(tester, 'Dune');
    });
    testWidgets(
      '''Find the file shows progress as soon as the picker closes''',
      (tester) async {
        await theLibraryHasTheLinkedBookWhoseFileIsMissing(tester, 'Dune');
        await theUserPicksTheFileForAndItsAccessGrantIsStillBeingChecked(
          tester,
          'Dune',
        );
        await aDialogWithCancelIsOnScreen(tester, 'Getting ready');
        await cancellingLinksNothingAndReleasesTheGrant(tester);
      },
    );
  });
}
