// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['library-import', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_app_is_running.dart';
import './../../../steps/i_tap_the_button.dart';
import './../../../steps/i_pick_the_file_in_the_file_picker.dart';
import './../../../steps/a_book_titled_appears_in_the_library.dart';
import './../../../steps/i_pick_files_in_one_selection.dart';
import './../../../steps/books_appear_in_the_library.dart';
import './../../../steps/i_dismiss_the_file_picker_without_choosing_a_file.dart';
import './../../../steps/the_library_is_unchanged.dart';
import './../../../steps/i_see_no_error_message.dart';
import './../../../steps/a_screen_reader_focuses_the_button.dart';
import './../../../steps/the_screen_reader_announces.dart';
import './../../../steps/the_button_tap_target_is_at_least_points.dart';

void main() {
  group('''Import audio files with the system file picker''', () {
    testWidgets('''Pick a single supported file''', (tester) async {
      await theAppIsRunning(tester);
      await iTapTheButton(tester, 'Add books');
      await iPickTheFileInTheFilePicker(tester, 'story.mp3');
      await aBookTitledAppearsInTheLibrary(tester, 'story');
    }, tags: ['wip']);
    testWidgets('''Pick several files at once''', (tester) async {
      await theAppIsRunning(tester);
      await iTapTheButton(tester, 'Add books');
      await iPickFilesInOneSelection(tester, 3, 'm4b');
      await booksAppearInTheLibrary(tester, 3);
    }, tags: ['wip']);
    testWidgets('''Cancel the picker''', (tester) async {
      await theAppIsRunning(tester);
      await iTapTheButton(tester, 'Add books');
      await iDismissTheFilePickerWithoutChoosingAFile(tester);
      await theLibraryIsUnchanged(tester);
      await iSeeNoErrorMessage(tester);
    }, tags: ['wip']);
    testWidgets('''Add button is accessible''', (tester) async {
      await theAppIsRunning(tester);
      await aScreenReaderFocusesTheButton(tester, 'Add books');
      await theScreenReaderAnnounces(tester, 'Add books');
      await theButtonTapTargetIsAtLeastPoints(tester, 'Add books', 44);
    }, tags: ['wip']);
  });
}
