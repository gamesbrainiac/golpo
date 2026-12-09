// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['library-import', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_app_is_running.dart';
import './../../../steps/a_batch_of_files_is_importing.dart';
import './../../../steps/the_progress_indicator_shows.dart';
import './../../../steps/a_screen_reader_focuses_the_progress_indicator.dart';
import './../../../steps/the_screen_reader_announces.dart';
import './../../../steps/the_button_tap_target_is_at_least_points.dart';
import './../../../steps/of_the_files_have_finished_importing.dart';
import './../../../steps/the_app_is_left.dart';
import './../../../steps/the_app_opens.dart';
import './../../../steps/the_import_continues.dart';
import './../../../steps/the_finished_files_are_not_imported_again.dart';

void main() {
  group('''Show import progress''', () {
    testWidgets('''Progress for a large import''', (tester) async {
      await theAppIsRunning(tester);
      await aBatchOfFilesIsImporting(tester, 5);
      await theProgressIndicatorShows(tester, 'chapter-3.mp3');
      await theProgressIndicatorShows(tester, '2 of 5');
    }, tags: ['wip']);
    testWidgets('''Progress is accessible''', (tester) async {
      await theAppIsRunning(tester);
      await aBatchOfFilesIsImporting(tester, 5);
      await aScreenReaderFocusesTheProgressIndicator(tester);
      await theScreenReaderAnnounces(tester, '40 percent complete');
      await theButtonTapTargetIsAtLeastPoints(tester, 'Cancel', 44);
    }, tags: ['wip']);
    testWidgets('''App sent to background''', (tester) async {
      await theAppIsRunning(tester);
      await aBatchOfFilesIsImporting(tester, 5);
      await ofTheFilesHaveFinishedImporting(tester, 2, 5);
      await theAppIsLeft(tester);
      await theAppOpens(tester);
      await theImportContinues(tester);
      await theFinishedFilesAreNotImportedAgain(tester, 2);
    }, tags: ['wip']);
  });
}
