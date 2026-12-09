// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['library-persistence', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_user_chooses.dart';
import './../../../steps/a_backup_file_is_produced_and_offered_through_the_share_sheet.dart';
import './../../../steps/the_library_is_not_empty.dart';
import './../../../steps/the_user_chooses_merge_or_replace_and_replace_requires_confirmation.dart';
import './../../../steps/a_screen_reader_focuses_the_export_and_import_controls.dart';
import './../../../steps/each_has_a_descriptive_label_and_a_tap_target_of_at_least44pt.dart';

void main() {
  group('''Backup export and import controls''', () {
    testWidgets('''Export''', (tester) async {
      await theUserChooses(tester, 'Export library data');
      await aBackupFileIsProducedAndOfferedThroughTheShareSheet(tester);
    }, tags: ['wip']);
    testWidgets('''Merge or replace''', (tester) async {
      await theLibraryIsNotEmpty(tester);
      await theUserChoosesMergeOrReplaceAndReplaceRequiresConfirmation(tester);
    }, tags: ['wip']);
    testWidgets('''Backup export is accessible''', (tester) async {
      await aScreenReaderFocusesTheExportAndImportControls(tester);
      await eachHasADescriptiveLabelAndATapTargetOfAtLeast44pt(tester);
    }, tags: ['wip']);
  });
}
