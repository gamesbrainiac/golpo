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
import './../../../steps/no_plugin_is_installed.dart';
import './../../../steps/the_empty_library_says.dart';
import './../../../steps/the_empty_library_offers_first_and_then.dart';
import './../../../steps/in_the_empty_library_opens_the_plugins_screen.dart';
import './../../../steps/the_plugin_is_enabled.dart';
import './../../../steps/the_empty_library_offers_only.dart';
import './../../../steps/the_plugin_host_could_not_start_with_the_reason.dart';
import './../../../steps/the_library_tab_shows_no_error.dart';

void main() {
  group('''Empty state''', () {
    testWidgets('''First launch''', (tester) async {
      await theLibraryIsOpenedWithNoBooks(tester);
      await anEmptyStateExplainsHowToAddBooks(tester);
      await theEmptyStateOffersTheAddAction(tester);
    });
    testWidgets('''Empty folder''', (tester) async {
      await theLibraryHasAnEmptyFolder(tester, 'Sci-fi');
      await theUserOpensTheFolder(tester, 'Sci-fi');
      await aFolderspecificEmptyStateIsShown(tester);
    });
    testWidgets('''Empty library without plugins''', (tester) async {
      await noPluginIsInstalled(tester);
      await theLibraryIsOpenedWithNoBooks(tester);
      await theEmptyLibrarySays(
        tester,
        'Add audiobooks from your device, or add a plugin to find books online.',
      );
      await theEmptyLibraryOffersFirstAndThen(
        tester,
        'Import audiobooks',
        'Add a plugin',
      );
      await inTheEmptyLibraryOpensThePluginsScreen(tester, 'Add a plugin');
    }, tags: ['wip']);
    testWidgets('''Empty library with a plugin installed''', (tester) async {
      await thePluginIsEnabled(tester, 'LibriVox');
      await theLibraryIsOpenedWithNoBooks(tester);
      await theEmptyLibraryOffersOnly(tester, 'Import audiobooks');
    }, tags: ['wip']);
    testWidgets('''Empty library when plugins could not start''', (
      tester,
    ) async {
      await thePluginHostCouldNotStartWithTheReason(
        tester,
        'Built-in plugins are not signed for release',
      );
      await theLibraryIsOpenedWithNoBooks(tester);
      await theEmptyLibraryOffersOnly(tester, 'Import audiobooks');
      await theLibraryTabShowsNoError(tester);
    }, tags: ['wip']);
  });
}
