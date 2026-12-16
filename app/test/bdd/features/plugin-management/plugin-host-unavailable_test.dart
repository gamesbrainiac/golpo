// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['plugin-management', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_library_has_the_book.dart';
import './../../../steps/the_plugin_host_could_not_start_with_the_reason.dart';
import './../../../steps/the_plugins_screen_is_opened.dart';
import './../../../steps/the_plugins_screen_shows_with_the_reason.dart';
import './../../../steps/the_library_tab_still_lists_the_book.dart';

void main() {
  group('''Plugin host failure''', () {
    testWidgets('''Plugin host failure leaves the library usable''', (
      tester,
    ) async {
      await theLibraryHasTheBook(tester, 'Dune');
      await thePluginHostCouldNotStartWithTheReason(
        tester,
        'Built-in plugins are not signed for release',
      );
      await thePluginsScreenIsOpened(tester);
      await thePluginsScreenShowsWithTheReason(
        tester,
        'Plugins could not start',
        'Built-in plugins are not signed for release',
      );
      await theLibraryTabStillListsTheBook(tester, 'Dune');
    }, tags: ['wip']);
  });
}
