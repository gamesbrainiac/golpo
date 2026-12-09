// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['library-organization', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_library_has_the_book_at_progress_the_book_at_progress_and_the_book_at_progress.dart';
import './../../../steps/the_user_selects_the_filter.dart';
import './../../../steps/only_the_book_is_listed.dart';
import './../../../steps/the_library_has_the_book_at_progress.dart';
import './../../../steps/a_message_says_no_books_match.dart';
import './../../../steps/the_message_offers_to_clear_the_filter.dart';

void main() {
  group('''Filter by listening status''', () {
    testWidgets('''In progress filter''', (tester) async {
      await theLibraryHasTheBookAtProgressTheBookAtProgressAndTheBookAtProgress(
        tester,
        'Started',
        40,
        'Fresh',
        0,
        'Done',
        100,
      );
      await theUserSelectsTheFilter(tester, 'In progress');
      await onlyTheBookIsListed(tester, 'Started');
    }, tags: ['wip']);
    testWidgets('''Not started filter''', (tester) async {
      await theLibraryHasTheBookAtProgressTheBookAtProgressAndTheBookAtProgress(
        tester,
        'Started',
        40,
        'Fresh',
        0,
        'Done',
        100,
      );
      await theUserSelectsTheFilter(tester, 'Not started');
      await onlyTheBookIsListed(tester, 'Fresh');
    }, tags: ['wip']);
    testWidgets('''Filter with no matches''', (tester) async {
      await theLibraryHasTheBookAtProgress(tester, 'Fresh', 0);
      await theUserSelectsTheFilter(tester, 'Finished');
      await aMessageSaysNoBooksMatch(tester);
      await theMessageOffersToClearTheFilter(tester);
    }, tags: ['wip']);
  });
}
