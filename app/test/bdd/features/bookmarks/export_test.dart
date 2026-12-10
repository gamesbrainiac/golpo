// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['bookmarks', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_book_with_three_bookmarks.dart';
import './../../../steps/the_user_taps_export.dart';
import './../../../steps/the_share_sheet_offers_a_text_file_with_three_entries.dart';
import './../../../steps/a_book_without_bookmarks.dart';
import './../../../steps/the_user_opens_the_menu.dart';
import './../../../steps/export_is_disabled.dart';

void main() {
  group('''Export bookmarks''', () {
    testWidgets('''Export''', (tester) async {
      await aBookWithThreeBookmarks(tester);
      await theUserTapsExport(tester);
      await theShareSheetOffersATextFileWithThreeEntries(tester);
    }, tags: ['wip']);
    testWidgets('''Nothing to export''', (tester) async {
      await aBookWithoutBookmarks(tester);
      await theUserOpensTheMenu(tester);
      await exportIsDisabled(tester);
    }, tags: ['wip']);
  });
}
