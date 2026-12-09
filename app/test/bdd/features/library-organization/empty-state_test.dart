// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['library-organization', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_library_is_opened_with_no_books.dart';
import './../../../steps/an_empty_state_explains_how_to_add_books.dart';
import './../../../steps/the_empty_state_offers_the_add_action.dart';
import './../../../steps/the_library_has_an_empty_folder.dart';
import './../../../steps/the_user_opens_the_folder.dart';
import './../../../steps/a_folderspecific_empty_state_is_shown.dart';

void main() {
  group('''Empty state''', () {
    testWidgets('''First launch''', (tester) async {
      await theLibraryIsOpenedWithNoBooks(tester);
      await anEmptyStateExplainsHowToAddBooks(tester);
      await theEmptyStateOffersTheAddAction(tester);
    }, tags: ['wip']);
    testWidgets('''Empty folder''', (tester) async {
      await theLibraryHasAnEmptyFolder(tester, 'Sci-fi');
      await theUserOpensTheFolder(tester, 'Sci-fi');
      await aFolderspecificEmptyStateIsShown(tester);
    }, tags: ['wip']);
  });
}
