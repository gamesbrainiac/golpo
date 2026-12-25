@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/settings/app_info.dart';
import 'package:golpo/features/settings/backup/backup_gateway.dart';
import 'package:golpo/platform/storage/free_space.dart';
import 'package:golpo/platform/storage/free_space_provider.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';

import '../../../support/library_harness.dart';

void main() {
  test('a real backup holds the companionTexts section', () async {
    final library = testLibrary;
    await library.ready;
    await library.addBook('Dune');
    final dir = Directory.systemTemp.createTempSync('golpo-backup-real-');
    addTearDown(() => dir.deleteSync(recursive: true));

    final container = ProviderContainer(
      overrides: [
        storageRootProvider.overrideWithValue(
          AsyncData(FixedStorageRoot(dir.path)),
        ),
        libraryDatabaseProvider.overrideWith((ref) async => library.db),
        appInfoProvider.overrideWithValue(
          const AppInfo(version: '1.2.3', buildNumber: '4'),
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(libraryDatabaseProvider.future);

    final result = await container.read(backupGatewayProvider).export(dir.path);

    expect(result, isA<BackupExported>());
    final exported = result as BackupExported;
    expect(exported.includedSections, contains('companionTexts'));
    final archive = await openBackup(
      const IoImportFileSystem(),
      exported.path,
      inflater: createIoZipInflater,
    );
    addTearDown(archive.close);
    expect(
      archive.manifest.optionalSections.map((s) => s.id),
      contains('companionTexts'),
    );
    expect(archive.books, hasLength(1));
  });

  group('free space on export', () {
    Future<(ProviderContainer, Directory)> open(
      FakeFreeSpaceProbe probe,
    ) async {
      final library = testLibrary;
      await library.ready;
      await library.addBook('Dune');
      final dir = Directory.systemTemp.createTempSync('golpo-backup-space-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final container = ProviderContainer(
        overrides: [
          storageRootProvider.overrideWithValue(
            AsyncData(FixedStorageRoot(dir.path)),
          ),
          libraryDatabaseProvider.overrideWith((ref) async => library.db),
          appInfoProvider.overrideWithValue(
            const AppInfo(version: '1.2.3', buildNumber: '4'),
          ),
          freeSpaceProbeProvider.overrideWithValue(probe),
        ],
      );
      addTearDown(container.dispose);
      await container.read(libraryDatabaseProvider.future);
      return (container, dir);
    }

    test('a known shortfall is refused before anything is written', () async {
      final probe = FakeFreeSpaceProbe(10);
      final (container, dir) = await open(probe);
      final target = Directory('${dir.path}/out')..createSync();

      final result = await container
          .read(backupGatewayProvider)
          .export(target.path);

      expect(result, isA<BackupInsufficientStorage>());
      expect((result as BackupInsufficientStorage).availableBytes, 10);
      expect(probe.asked, [target.path]);
      expect(target.listSync(), isEmpty, reason: 'no file, no .part');
    });

    test('unknown free space proceeds', () async {
      final (container, dir) = await open(FakeFreeSpaceProbe());
      final target = Directory('${dir.path}/out')..createSync();

      final result = await container
          .read(backupGatewayProvider)
          .export(target.path);

      expect(result, isA<BackupExported>());
      expect(target.listSync().map((e) => e.path), [
        (result as BackupExported).path,
      ]);
    });
  });
}
