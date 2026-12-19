import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/import/import_lifecycle.dart';
import 'package:golpo/features/library/import/library_importer.dart';
import 'package:golpo/features/library/import/watched_folder_hook.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/testing.dart';

import '../../../support/import_harness.dart';

final class _NoopImporter implements LibraryImporter {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      Future<ImportSummary>.value(ImportSummary());
}

void main() {
  test('scans at launch, stops in the background, scans on return', () async {
    final folder = FakeWatchedFolder();
    final lifecycle = FakeLifecycleSource();
    final container = ProviderContainer(
      overrides: [
        watchedFolderSourceProvider.overrideWith((ref) async => folder),
        appLifecycleSourceProvider.overrideWithValue(lifecycle),
        libraryImporterProvider.overrideWith((ref) async => _NoopImporter()),
        staleImportCleanupProvider.overrideWith((ref) async {}),
      ],
    );
    addTearDown(container.dispose);

    final watcher = await container.read(folderWatcherProvider.future);
    await watcher.whenIdle();
    expect(folder.listings, 1);
    expect(watcher.status, WatchedFolderStatus.watching);

    lifecycle.go(AppLifecycleState.paused);
    lifecycle.go(AppLifecycleState.resumed);
    await watcher.whenIdle();
    expect(folder.listings, 2);
  });

  test('no folder chosen: nothing is scanned, no importer is built', () async {
    final container = ProviderContainer(
      overrides: [
        watchedFolderSourceProvider.overrideWith((ref) async => null),
        appLifecycleSourceProvider.overrideWithValue(FakeLifecycleSource()),
        libraryImporterProvider.overrideWith(
          (ref) async => throw StateError('importer must not be built'),
        ),
      ],
    );
    addTearDown(container.dispose);

    final watcher = await container.read(folderWatcherProvider.future);
    expect(watcher.status, WatchedFolderStatus.noFolder);
  });
}
