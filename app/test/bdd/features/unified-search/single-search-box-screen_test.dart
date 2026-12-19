// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['unified-search', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_search_tab_is_open_and_no_plugin_is_enabled_for_search.dart';
import './../../../steps/the_library_contains_the_book.dart';
import './../../../steps/the_user_searches.dart';
import './../../../steps/the_section_shows.dart';
import './../../../steps/the_note_is_shown.dart';
import './../../../steps/the_note_links_to_the_plugin_list.dart';

void main() {
  group('''Single search box screen''', () {
    testWidgets('''No eligible plugins''', (tester) async {
      await theSearchTabIsOpenAndNoPluginIsEnabledForSearch(tester);
      await theLibraryContainsTheBook(tester, 'Dracula');
      await theUserSearches(tester, 'dracula');
      await theSectionShows(tester, 'In your library', 'Dracula');
      await theNoteIsShown(tester, 'Add a plugin to search catalogues');
      await theNoteLinksToThePluginList(tester);
    }, tags: ['wip']);
  });
}
