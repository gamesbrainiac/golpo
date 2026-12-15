// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['library-import', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_app_is_running.dart';
import './../../../steps/i_tap_the_button.dart';
import './../../../steps/the_choices_and_are_offered.dart';
import './../../../steps/each_add_choice_has_a_screen_reader_label_and_a_tap_target_of_at_least_points.dart';
import './../../../steps/the_app_is_running_in_landscape_on_a_tablet.dart';
import './../../../steps/the_choices_and_are_fully_visible_and_can_be_tapped.dart';
import './../../../steps/the_platform_is_android.dart';
import './../../../steps/i_choose_and_pick_a_folder_of_audio_files_named.dart';
import './../../../steps/a_book_titled_appears_in_the_library.dart';
import './../../../steps/i_choose_and_dismiss_the_folder_picker.dart';
import './../../../steps/the_library_is_unchanged.dart';
import './../../../steps/i_see_no_error_message.dart';

void main() {
  group('''Add books offers Files and Folder''', () {
    testWidgets('''Add books offers Files and Folder''', (tester) async {
      await theAppIsRunning(tester);
      await iTapTheButton(tester, 'Add books');
      await theChoicesAndAreOffered(tester, 'Files', 'Folder');
      await eachAddChoiceHasAScreenReaderLabelAndATapTargetOfAtLeastPoints(
        tester,
        44,
      );
    }, tags: ['wip']);
    testWidgets('''Add books choice in landscape''', (tester) async {
      await theAppIsRunningInLandscapeOnATablet(tester);
      await iTapTheButton(tester, 'Add books');
      await theChoicesAndAreFullyVisibleAndCanBeTapped(
        tester,
        'Files',
        'Folder',
      );
    }, tags: ['wip']);
    testWidgets('''Pick a folder on Android''', (tester) async {
      await theAppIsRunning(tester);
      await thePlatformIsAndroid(tester);
      await iTapTheButton(tester, 'Add books');
      await iChooseAndPickAFolderOfAudioFilesNamed(tester, 'Folder', 'Dune');
      await aBookTitledAppearsInTheLibrary(tester, 'Dune');
    }, tags: ['wip']);
    testWidgets('''Cancel the folder picker''', (tester) async {
      await theAppIsRunning(tester);
      await iTapTheButton(tester, 'Add books');
      await iChooseAndDismissTheFolderPicker(tester, 'Folder');
      await theLibraryIsUnchanged(tester);
      await iSeeNoErrorMessage(tester);
    }, tags: ['wip']);
  });
}
