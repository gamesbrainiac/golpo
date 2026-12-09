// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['library-persistence', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_platform_makes_an_automatic_cloud_backup_of_the_app.dart';
import './../../../steps/the_audio_and_cover_storage_directories_are_excluded_from_it.dart';

void main() {
  group('''Audio excluded from platform backup''', () {
    testWidgets('''Audio excluded from platform backup''', (tester) async {
      await thePlatformMakesAnAutomaticCloudBackupOfTheApp(tester);
      await theAudioAndCoverStorageDirectoriesAreExcludedFromIt(tester);
    }, tags: ['wip']);
  });
}
