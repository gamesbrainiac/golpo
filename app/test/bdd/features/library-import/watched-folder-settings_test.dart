// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['library-import', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_platform_is_android.dart';
import './../../../steps/no_watched_folder_has_been_chosen.dart';
import './../../../steps/i_pick_a_folder_with_audio_files_in_settings_with_the_system_folder_picker.dart';
import './../../../steps/the_audio_files_in_that_folder_are_imported.dart';
import './../../../steps/the_chosen_folder_is_kept_after_restart.dart';
import './../../../steps/access_to_the_chosen_folder_was_removed.dart';
import './../../../steps/the_app_launches.dart';
import './../../../steps/the_watcher_is_off.dart';
import './../../../steps/settings_offers_to_choose_a_folder_again.dart';

void main() {
  group('''Choose the watched folder on Android''', () {
    testWidgets('''Android folder chosen''', (tester) async {
      await thePlatformIsAndroid(tester);
      await noWatchedFolderHasBeenChosen(tester);
      await iPickAFolderWithAudioFilesInSettingsWithTheSystemFolderPicker(
        tester,
      );
      await theAudioFilesInThatFolderAreImported(tester);
      await theChosenFolderIsKeptAfterRestart(tester);
    }, tags: ['wip']);
    testWidgets('''Android folder access revoked''', (tester) async {
      await thePlatformIsAndroid(tester);
      await accessToTheChosenFolderWasRemoved(tester);
      await theAppLaunches(tester);
      await theWatcherIsOff(tester);
      await settingsOffersToChooseAFolderAgain(tester);
    }, tags: ['wip']);
  });
}
