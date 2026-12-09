// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['library-persistence', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_migration_throws_an_error.dart';
import './../../../steps/the_original_database_is_restored_the_app_starts_in_readonly_recovery_mode_and_the_user_is_told_what_happened.dart';
import './../../../steps/the_database_is_from_a_newer_app_version.dart';
import './../../../steps/the_app_does_not_modify_it_and_tells_the_user_to_update.dart';

void main() {
  group('''Versioned schema with migrations, recovery screens''', () {
    testWidgets('''Migration fails''', (tester) async {
      await aMigrationThrowsAnError(tester);
      await theOriginalDatabaseIsRestoredTheAppStartsInReadonlyRecoveryModeAndTheUserIsToldWhatHappened(
        tester,
      );
    }, tags: ['wip']);
    testWidgets('''Newer database than app''', (tester) async {
      await theDatabaseIsFromANewerAppVersion(tester);
      await theAppDoesNotModifyItAndTellsTheUserToUpdate(tester);
    }, tags: ['wip']);
  });
}
