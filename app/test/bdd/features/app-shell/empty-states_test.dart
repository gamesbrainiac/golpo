// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['app-shell', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_app_is_running_on_the_tab.dart';
import './../../../steps/the_library_contains_no_books.dart';
import './../../../steps/the_empty_state_is_shown.dart';
import './../../../steps/the_empty_state_explains_how_to_add_audiobooks.dart';
import './../../../steps/the_empty_state_offers_an_import_action.dart';

void main() {
  group('''Empty states''', () {
    testWidgets('''Empty library''', (tester) async {
      await theAppIsRunningOnTheTab(tester, 'Library');
      await theLibraryContainsNoBooks(tester);
      await theEmptyStateIsShown(tester, 'Library');
      await theEmptyStateExplainsHowToAddAudiobooks(tester);
      await theEmptyStateOffersAnImportAction(tester);
    }, tags: ['wip']);
  });
}
