// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['library-organization', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_library_has_the_book.dart';
import './../../../steps/the_user_types_into_the_search_field.dart';
import './../../../steps/a_noresults_message_is_shown.dart';
import './../../../steps/the_library_is_browsing_the_folder_sorted_by.dart';
import './../../../steps/the_user_has_typed_into_the_search_field.dart';
import './../../../steps/the_user_clears_the_search_field.dart';
import './../../../steps/the_folder_is_shown_again_sorted_by.dart';

void main() {
  group('''Search results display''', () {
    testWidgets('''No results''', (tester) async {
      await theLibraryHasTheBook(tester, 'Dune');
      await theUserTypesIntoTheSearchField(tester, 'zzz');
      await aNoresultsMessageIsShown(tester);
    }, tags: ['wip']);
    testWidgets('''Clear search''', (tester) async {
      await theLibraryIsBrowsingTheFolderSortedBy(tester, 'Sci-fi', 'author');
      await theUserHasTypedIntoTheSearchField(tester, 'dun');
      await theUserClearsTheSearchField(tester);
      await theFolderIsShownAgainSortedBy(tester, 'Sci-fi', 'author');
    }, tags: ['wip']);
  });
}
