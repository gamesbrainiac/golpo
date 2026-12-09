// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['library-organization', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_library_has_the_book.dart';
import './../../../steps/the_user_saves_an_empty_title_for.dart';
import './../../../steps/the_save_is_refused.dart';
import './../../../steps/the_title_field_shows_an_error.dart';

void main() {
  group('''Edit title validation''', () {
    testWidgets('''Empty title rejected''', (tester) async {
      await theLibraryHasTheBook(tester, 'Dune');
      await theUserSavesAnEmptyTitleFor(tester, 'Dune');
      await theSaveIsRefused(tester);
      await theTitleFieldShowsAnError(tester);
    }, tags: ['wip']);
  });
}
