// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['library-organization', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_library_has_the_book_at_progress.dart';
import './../../../steps/the_user_chooses_reset_progress_for_and_confirms.dart';
import './../../../steps/the_row_of_shows_the_text.dart';
import './../../../steps/the_user_chooses_reset_progress_for_and_cancels_the_confirmation.dart';

void main() {
  group('''Reset progress with confirmation''', () {
    testWidgets('''Reset progress with confirmation''', (tester) async {
      await theLibraryHasTheBookAtProgress(tester, 'Dune', 42);
      await theUserChoosesResetProgressForAndConfirms(tester, 'Dune');
      await theRowOfShowsTheText(tester, 'Dune', '0%');
      await theRowOfShowsTheText(tester, 'Dune', 'Not started');
    }, tags: ['wip']);
    testWidgets('''Cancel reset''', (tester) async {
      await theLibraryHasTheBookAtProgress(tester, 'Dune', 42);
      await theUserChoosesResetProgressForAndCancelsTheConfirmation(
        tester,
        'Dune',
      );
      await theRowOfShowsTheText(tester, 'Dune', '42%');
    }, tags: ['wip']);
  });
}
