// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['library-import', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_app_is_running.dart';
import './../../../steps/an_import_finished_with_imported_files_and_failed_file.dart';
import './../../../steps/the_import_summary_appears.dart';
import './../../../steps/the_screen_reader_announces.dart';

void main() {
  group('''Import summary accessibility''', () {
    testWidgets('''Summary is accessible''', (tester) async {
      await theAppIsRunning(tester);
      await anImportFinishedWithImportedFilesAndFailedFile(tester, 2, 1);
      await theImportSummaryAppears(tester);
      await theScreenReaderAnnounces(
        tester,
        '2 books imported, 1 file could not be imported',
      );
    });
  });
}
