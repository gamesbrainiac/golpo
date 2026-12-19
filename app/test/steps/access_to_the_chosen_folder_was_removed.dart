import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/library_harness.dart';
import '../support/watched_folder_harness.dart';

/// Usage: access to the chosen folder was removed
///
/// The folder is stored as the watched folder, but the system no longer holds
/// its grant.
Future<void> accessToTheChosenFolderWasRemoved(WidgetTester tester) async {
  seedWatchedTree();
  importRigDocuments().revoke(watchedTree);
  await tester.runAsync(
    () =>
        DriftSettingsStore(testLibrary.db)
            .setString(watchedFolderTreeSettingKey, watchedTree),
  );
}
