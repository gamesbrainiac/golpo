import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/delete_book.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/settings/app_info.dart';
import 'package:golpo/features/settings/theme_mode_controller.dart';
import 'package:golpo/platform/documents/document_access_provider.dart';
import 'package:golpo/platform/storage/free_space_provider.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_backup_io.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:path/path.dart' as p;

/// What a backup file holds, read from its header before anything is
/// restored.
sealed class BackupPreview {
  const BackupPreview();
}

/// A readable backup.
final class BackupPreviewReady extends BackupPreview {
  const BackupPreviewReady({
    required this.books,
    required this.folders,
    this.createdAt,
  });

  final int books;
  final int folders;
  final DateTime? createdAt;
}

/// The file is not a usable backup; [message] is for the user.
final class BackupPreviewRefused extends BackupPreview {
  const BackupPreviewRefused(this.message);

  final String message;
}

/// The core backup exporter and importer as the Settings section uses them,
/// behind an interface so widget tests need no files.
abstract interface class BackupGateway {
  /// How many items (books and folders, top level) the library holds.
  Future<int> libraryItemCount();

  /// Writes a backup into the folder [directory] and returns the outcome.
  Future<BackupExportResult> export(String directory);

  /// Reads the header of the backup at [path].
  Future<BackupPreview> inspect(String path);

  /// Restores the backup at [path].
  Future<BackupImportResult> import(String path, BackupImportMode mode);
}

/// The gateway over the open library.
final backupGatewayProvider = Provider<BackupGateway>(CoreBackupGateway.new);

/// [BackupGateway] on the core classes and the app's providers.
final class CoreBackupGateway implements BackupGateway {
  CoreBackupGateway(this._ref);

  final Ref _ref;

  BackupSectionRegistry _registry() {
    final registry = BackupSectionRegistry();
    _ref.read(libraryFeatureRegistryProvider).registerBackupSections(registry);
    return registry;
  }

  @override
  Future<int> libraryItemCount() async {
    final repository = await _ref.read(libraryRepositoryProvider.future);
    return (await repository.listChildren(null)).length;
  }

  @override
  Future<BackupExportResult> export(String directory) async {
    final db = await _ref.read(libraryDatabaseProvider.future);
    final repository = await _ref.read(libraryRepositoryProvider.future);
    final progress = await _ref.read(progressStoreProvider.future);
    final resolver = await _ref.read(storageResolverProvider.future);
    final info = _ref.read(appInfoProvider);
    final fileSystem = _ref.read(libraryFileSystemProvider);
    final exporter = BackupExporter(
      library: repository,
      progress: progress,
      settings: DriftSettingsStore(db),
      storage: resolver,
      sourceFileSystem: fileSystem,
      now: DateTime.now,
      appVersion: info.version,
      schemaVersion: LibraryDatabase.currentSchemaVersion,
      registry: _registry(),
      deflater: createIoZipDeflater,
    );
    final t = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final name =
        'golpo-backup-${t.year}-${two(t.month)}-${two(t.day)}-'
        '${two(t.hour)}${two(t.minute)}${two(t.second)}.zip';
    return exporter.export(
      BackupDestination(
        fileSystem: fileSystem,
        path: p.join(directory, name),
        // Unknown (null) means "proceed": the exporter then relies on the
        // failure while writing, which leaves no file.
        freeSpaceBytes: () =>
            _ref.read(freeSpaceProbeProvider).freeBytes(directory),
      ),
    );
  }

  @override
  Future<BackupPreview> inspect(String path) async {
    try {
      final archive = await openBackup(
        const IoImportFileSystem(),
        path,
        inflater: createIoZipInflater,
      );
      try {
        return BackupPreviewReady(
          books: archive.books.length,
          folders: archive.items.whereType<BackupFolderRecord>().length,
          createdAt: archive.manifest.createdAt,
        );
      } finally {
        await archive.close();
      }
    } on BackupRefusal catch (r) {
      return BackupPreviewRefused(r.message);
    } on FileSystemException {
      return const BackupPreviewRefused(backupUnreadableMessage);
    }
  }

  @override
  Future<BackupImportResult> import(String path, BackupImportMode mode) async {
    final db = await _ref.read(libraryDatabaseProvider.future);
    final resolver = await _ref.read(storageResolverProvider.future);
    final progress = await _ref.read(progressStoreProvider.future);
    final importer = BackupImporter(
      database: db,
      storage: resolver,
      fileSystem: _ref.read(libraryFileSystemProvider),
      documents: _ref.read(documentAccessProvider),
      linkedReader: const FdLinkedDocumentReader(),
      registry: _registry(),
      features: _ref.read(libraryFeatureRegistryProvider),
      progress: progress,
      inflater: createIoZipInflater,
    );
    final result = await importer.import(
      const IoImportFileSystem(),
      path,
      mode: mode,
    );
    // A restored theme mode shows at once (and reaches the first-frame cache).
    await _ref.read(themeModeProvider.notifier).reloadFromStore();
    return result;
  }
}
