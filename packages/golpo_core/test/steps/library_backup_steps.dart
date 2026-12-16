/// Real steps for the backup export scenarios (LIB-111), on the scenario's
/// Drift database and an in-memory destination.
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/backup_test_support.dart';
import '../support/import_test_file_systems.dart';
import 'library_repository_world.dart';
import 'registry.dart';

const _root = '/data/golpo-root';
const _dest = '/out/golpo.backup.zip';

BackupSectionRegistry _registry(ScenarioContext ctx) =>
    (ctx.state['backupRegistry'] ??= BackupSectionRegistry())
        as BackupSectionRegistry;

BackupExporter _exporter(ScenarioContext ctx, LibraryWorld w) => BackupExporter(
  library: w.repo,
  progress: w.store,
  settings: DriftSettingsStore(w.db),
  storage: const StorageResolver(FixedStorageRoot(_root)),
  sourceFileSystem: MemoryImportFileSystem(),
  now: () => DateTime.utc(2026, 12, 9, 12),
  appVersion: 'test',
  schemaVersion: LibraryDatabase.currentSchemaVersion,
  registry: _registry(ctx),
);

Future<void> _export(
  ScenarioContext ctx,
  LibraryWorld w, {
  int? capacityBytes,
}) async {
  final dest = CaptureFileSystem(capacityBytes: capacityBytes);
  ctx.state['backupDest'] = dest;
  ctx.state['backupResult'] = await _exporter(
    ctx,
    w,
  ).export(BackupDestination(fileSystem: dest, path: _dest));
}

/// Registers the backup export steps.
void registerLibraryBackupSteps(StepRegistry registry) {
  registry.define('the bookmarks feature registered a backup section', (
    ctx,
    args,
  ) async {
    final w = LibraryWorld.of(ctx);
    final book = await w.repo.createBook(const NewBook(title: 'Marked'));
    await DriftSettingsStore(w.db).setString('theme.mode', 'dark');
    ctx.state['bookId'] = book.id;
    _registry(ctx).register(
      FunctionBackupSection(
        id: 'bookmarks',
        version: 1,
        export: (_) async => BackupSectionExport({
          'bookmarks': [
            {'bookId': book.id, 'positionMs': 1000},
          ],
        }),
      ),
    );
  });

  registry.define('the user exports', (ctx, args) async {
    await _export(ctx, LibraryWorld.of(ctx));
  });

  registry
    ..define('the user exports the library data', (ctx, args) async {
      await _export(ctx, LibraryWorld.of(ctx));
    })
    ..define(
      'the backup holds the document reference, display name, size and content hash of {string}',
      (ctx, args) async {
        final w = LibraryWorld.of(ctx);
        try {
          final result = ctx.state['backupResult'];
          expect(result, isA<BackupExported>());
          final dest = ctx.state['backupDest']! as CaptureFileSystem;
          final zip = readZip(dest.bytesOf(_dest));
          final items = (zip['sections/library.json']!.json! as Map)['items']!;
          final book = (items as List).cast<Map<String, Object?>>().single;
          final file = (book['files']! as List)
              .cast<Map<String, Object?>>()
              .single;
          final stored = (await w.repo.getBook(book['id']! as String))!;
          final part = stored.files.single;
          final link = part.link!;
          expect(link.displayName, args[0]);
          expect(file['documentUri'], link.documentUri);
          expect(file['grantUri'], link.grantUri);
          expect(file['displayName'], args[0]);
          expect(file['sizeBytes'], part.sizeBytes);
          expect(file['modifiedAtMs'], link.modifiedAt.millisecondsSinceEpoch);
          expect(stored.book.contentHash, isNotNull);
          expect(book['contentHash'], stored.book.contentHash);
        } finally {
          await w.dispose();
        }
      },
    )
    ..define('the backup holds no audio', (ctx, args) {
      final dest = ctx.state['backupDest']! as CaptureFileSystem;
      final zip = readZip(dest.bytesOf(_dest));
      for (final name in zip.keys) {
        final lower = name.toLowerCase();
        expect(audioExtensions.any(lower.endsWith), isFalse, reason: name);
      }
    });

  registry.define(
    'the backup file contains that section beside the library data',
    (ctx, args) async {
      final w = LibraryWorld.of(ctx);
      try {
        final result = ctx.state['backupResult'];
        expect(result, isA<BackupExported>());
        final dest = ctx.state['backupDest']! as CaptureFileSystem;
        final zip = readZip(dest.bytesOf(_dest));
        expect(
          zip.keys,
          containsAll([
            'manifest.json',
            'sections/library.json',
            'sections/progress.json',
            'sections/settings.json',
            'sections/bookmarks.json',
          ]),
        );
        final library = zip['sections/library.json']!.json! as Map;
        expect(
          [for (final i in library['items']! as List) (i as Map)['id']],
          [ctx.state['bookId']],
        );
        final bookmarks = zip['sections/bookmarks.json']!.json! as Map;
        expect((bookmarks['bookmarks']! as List).single, {
          'bookId': ctx.state['bookId'],
          'positionMs': 1000,
        });
      } finally {
        await w.dispose();
      }
    },
  );

  registry.define('the library is empty', (ctx, args) async {
    final w = LibraryWorld.of(ctx);
    expect(await w.repo.listChildren(null), isEmpty);
    await DriftSettingsStore(w.db).setString('theme.mode', 'dark');
  });

  registry.define('the export still succeeds with settings only', (
    ctx,
    args,
  ) async {
    final w = LibraryWorld.of(ctx);
    try {
      await _export(ctx, w);
      final result = ctx.state['backupResult'];
      expect(result, isA<BackupExported>());
      expect((result! as BackupExported).itemCount, 0);
      final dest = ctx.state['backupDest']! as CaptureFileSystem;
      final zip = readZip(dest.bytesOf(_dest));
      expect((zip['sections/library.json']!.json! as Map)['items'], isEmpty);
      expect(
        (zip['sections/progress.json']!.json! as Map)['progress'],
        isEmpty,
      );
      expect((zip['sections/settings.json']!.json! as Map)['settings'], {
        'theme.mode': 'dark',
      });
    } finally {
      await w.dispose();
    }
  });

  registry.define('writing the backup fails for lack of space', (
    ctx,
    args,
  ) async {
    final w = LibraryWorld.of(ctx);
    await w.repo.createBook(const NewBook(title: 'Some book'));
    await _export(ctx, w, capacityBytes: 64);
  });

  registry.define('the user sees an error and no partial file is left', (
    ctx,
    args,
  ) async {
    final w = LibraryWorld.of(ctx);
    try {
      // The typed result is what the UI turns into the error message.
      expect(ctx.state['backupResult'], isA<BackupInsufficientStorage>());
      final dest = ctx.state['backupDest']! as CaptureFileSystem;
      expect(dest.files, isEmpty);
    } finally {
      await w.dispose();
    }
  });
}
