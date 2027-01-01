import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/app.dart';
import 'package:golpo/features/library/import/library_importer.dart';
import 'package:golpo/features/library/import/watched_folder_hook.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:golpo/features/settings/watched_folder_text.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/testing.dart' show FakeDocumentAccess;

import 'import_harness.dart';
import 'library_harness.dart';
import 'settings_section.dart';
import 'shell_harness.dart';

/// The folder the watched-folder scenarios choose or lost access to.
const watchedTree =
    'content://com.android.externalstorage.documents/tree/primary%3AAudiobooks';

/// Pumps Settings, Watched folder as on Android with the scenario's fake picker and documents
/// under the app, unless a step already pumped the app. A file is listed
/// only after it was seen at two scans, so the stability window is zero.
Future<void> pumpWatchedFolderSettings(
  WidgetTester tester, {
  bool force = false,
}) async {
  if (golpoAppPumped && !force) return;
  final rig = importRig();
  await pumpGolpoApp(
    tester,
    location: AppRoutes.settings,
    storagePath: rig.storage.path,
    overrides: [
      ...rig.overridesWithScript,
      // Cleaning up crashed imports is covered by its own tests.
      staleImportCleanupProvider.overrideWith((ref) async {}),
      watchedFolderPlatformProvider.overrideWithValue(
        platformIsAndroid
            ? WatchedFolderPlatform.android
            : WatchedFolderPlatform.other,
      ),
      watchedFolderLimitsProvider.overrideWithValue(
        const WatchedFolderLimits(stabilityWindow: Duration.zero),
      ),
    ],
  );
  if (platformIsAndroid) {
    await openSettingsSection(tester, SettingsSection.watchedFolder);
  }
}

/// Puts the tree with one audio file into the scenario's documents.
void seedWatchedTree() {
  final rig = importRig();
  final bytes = File(fixturePath('untagged.mp3')).readAsBytesSync();
  rig.documents
    ..addTree(watchedTree)
    ..seedGrant(watchedTree)
    ..addDocument(
      '$watchedTree/story',
      displayName: 'story.mp3',
      sizeBytes: bytes.length,
      lastModifiedMs: 7,
      parentTree: watchedTree,
      bytes: bytes,
    );
}

/// The watched folder setting as stored in the scenario's library.
Future<String?> storedWatchedFolder(WidgetTester tester) async =>
    tester.runAsync<String?>(
      () =>
          DriftSettingsStore(testLibrary.db)
              .getString(watchedFolderTreeSettingKey),
    );

ProviderContainer watchedFolderContainer(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(GolpoApp)));

/// The running watcher.
Future<FolderWatcher> runningWatcher(WidgetTester tester) async =>
    (await tester.runAsync(
      () => watchedFolderContainer(tester).read(folderWatcherProvider.future),
    ))!;

/// The row's wording for [text], for the steps.
const chooseAgainLabel = watchedFolderChooseAgain;

/// The fake documents of the scenario.
FakeDocumentAccess importRigDocuments() => importRig().documents;
