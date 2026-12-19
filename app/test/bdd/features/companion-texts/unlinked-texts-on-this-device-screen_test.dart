// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['companion-texts', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_settings_storage_unlinked_texts_list_shows_the_texts_and.dart';
import './../../../steps/the_user_deletes_the_text_from_the_unlinked_texts_list_and_confirms.dart';
import './../../../steps/the_file_and_records_of_are_removed.dart';
import './../../../steps/the_total_size_of_the_list_updates.dart';
import './../../../steps/the_settings_storage_unlinked_texts_list_has_no_texts.dart';
import './../../../steps/the_unlinked_texts_list_opens.dart';
import './../../../steps/it_shows_an_empty_state_explaining_that_unlinked_texts_appear_here_after_unlink_with.dart';

void main() {
  group('''Unlinked texts on this device screen''', () {
    testWidgets('''Delete unlinked texts''', (tester) async {
      await theSettingsStorageUnlinkedTextsListShowsTheTextsAnd(
        tester,
        'Dracula',
        'Emma',
      );
      await theUserDeletesTheTextFromTheUnlinkedTextsListAndConfirms(
        tester,
        'Dracula',
      );
      await theFileAndRecordsOfAreRemoved(tester, 'Dracula');
      await theTotalSizeOfTheListUpdates(tester);
    }, tags: ['wip']);
    testWidgets('''Empty unlinked list''', (tester) async {
      await theSettingsStorageUnlinkedTextsListHasNoTexts(tester);
      await theUnlinkedTextsListOpens(tester);
      await itShowsAnEmptyStateExplainingThatUnlinkedTextsAppearHereAfterUnlinkWith(
        tester,
        'Keep file',
      );
    }, tags: ['wip']);
  });
}
