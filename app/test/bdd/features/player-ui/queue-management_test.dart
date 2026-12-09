// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['player-ui', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_user_chooses_on_a_library_row.dart';
import './../../../steps/the_book_appears_at_the_end_of_the_queue.dart';
import './../../../steps/a_screen_reader_is_on_and_the_queue_holds_three_books.dart';
import './../../../steps/the_user_opens_the_item_actions.dart';
import './../../../steps/and_are_available.dart';
import './../../../steps/the_user_taps_clear_and_confirms.dart';
import './../../../steps/the_queue_is_empty.dart';

void main() {
  group('''Queue management''', () {
    testWidgets('''Add to queue''', (tester) async {
      await theUserChoosesOnALibraryRow(tester, 'Add to queue');
      await theBookAppearsAtTheEndOfTheQueue(tester);
    }, tags: ['wip']);
    testWidgets('''Reorder without drag''', (tester) async {
      await aScreenReaderIsOnAndTheQueueHoldsThreeBooks(tester);
      await theUserOpensTheItemActions(tester);
      await andAreAvailable(tester, 'Move up', 'Move down');
    }, tags: ['wip']);
    testWidgets('''Clear the queue''', (tester) async {
      await theUserTapsClearAndConfirms(tester);
      await theQueueIsEmpty(tester);
    }, tags: ['wip']);
  });
}
