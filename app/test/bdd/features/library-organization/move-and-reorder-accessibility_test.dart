// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['library-organization', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_library_has_the_book.dart';
import './../../../steps/a_screen_reader_user_opens_the_item_actions_of.dart';
import './../../../steps/the_action_is_available.dart';

void main() {
  group('''Move and reorder without dragging''', () {
    testWidgets('''Reorder without drag''', (tester) async {
      await theLibraryHasTheBook(tester, 'Dune');
      await aScreenReaderUserOpensTheItemActionsOf(tester, 'Dune');
      await theActionIsAvailable(tester, 'Move up');
      await theActionIsAvailable(tester, 'Move down');
    }, tags: ['wip']);
  });
}
