/// Real steps for the backup import scenarios (LIB-112): backups are
/// exported from a source library (or the scenario's own one) and restored
/// into the scenario's Drift database, with an in-memory storage root and
/// fake document grants.
library;

import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/testing.dart';
import 'package:golpo_core/library_backup_io.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../support/backup_test_support.dart';
import '../support/import_test_file_systems.dart';
import '../support/zip_fixtures.dart';
import 'library_repository_world.dart';
import 'library_storage_steps.dart' show runUnderNetworkGuard;
import 'registry.dart';

const _root = '/data/golpo-root';
const _storage = StorageResolver(FixedStorageRoot(_root));
const _backupPath = '/in/golpo.backup.zip';
const _key = 'backupImport';

String _uri(String name) => 'content://docs.test/document/$name';

/// A library with its storage root and grants: the scenario's own (backed by
/// [LibraryWorld]) or a source device that only exports.
final class _Device {
  _Device(this.db, this.repo, this.progress);

  factory _Device.source() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final db = LibraryDatabase(NativeDatabase.memory());
    return _Device(db, DriftLibraryRepository(db), DriftProgressStore(db));
  }

  final LibraryDatabase db;
  final DriftLibraryRepository repo;
  final ProgressStore progress;
  final MemoryImportFileSystem fs = MemoryImportFileSystem();
  final FakeDocumentAccess docs = FakeDocumentAccess();
  late final FakeLinkedDocumentReader reader = FakeLinkedDocumentReader(
    access: docs,
  );

  DriftSettingsStore get settings => DriftSettingsStore(db);

  Future<LibraryBook> copiedBook(
    String title, {
    String? parentId,
    bool onDisk = true,
  }) async {
    final id = 'book-${title.toLowerCase()}';
    if (onDisk) fs.addFile('$_root/Books/$id/$title.mp3', [1, 2, 3]);
    return repo.createBook(
      NewBook(
        id: id,
        title: title,
        parentId: parentId,
        contentHash: 'hash-of-$id',
        files: [
          NewBookFile(
            relativePath: '$title.mp3',
            sizeBytes: 3,
            durationMs: 600000,
          ),
        ],
      ),
    );
  }

  void document(String name, List<int> bytes, {required bool granted}) {
    final uri = _uri(name);
    docs.addDocument(
      uri,
      displayName: name,
      sizeBytes: bytes.length,
      bytes: Uint8List.fromList(bytes),
    );
    reader.bytes[uri] = Uint8List.fromList(bytes);
    if (granted) docs.seedGrant(uri);
  }

  Future<Uint8List> export({BackupSectionRegistry? registry}) async {
    final dest = CaptureFileSystem();
    final result = await BackupExporter(
      library: repo,
      progress: progress,
      settings: settings,
      storage: _storage,
      sourceFileSystem: fs,
      now: () => DateTime.utc(2026, 12, 19, 10),
      appVersion: 'test',
      schemaVersion: LibraryDatabase.currentSchemaVersion,
      registry: registry,
      deflater: createIoZipDeflater,
    ).export(BackupDestination(fileSystem: dest, path: '/out/backup.zip'));
    expect(result, isA<BackupExported>());
    return dest.bytesOf('/out/backup.zip');
  }

  Future<BackupImportResult> import(
    List<int> backup, {
    BackupImportMode mode = BackupImportMode.merge,
  }) {
    final source = MemoryImportFileSystem()..addFile(_backupPath, backup);
    return BackupImporter(
      database: db,
      storage: _storage,
      fileSystem: fs,
      documents: docs,
      linkedReader: reader,
      progress: progress,
      inflater: createIoZipInflater,
    ).import(source, _backupPath, mode: mode);
  }

  Future<BookAvailability> availability(String bookId) async {
    final checker = LibraryAvailability(
      repo,
      _storage,
      scanChecker: _MemoryChecker(fs),
      documents: docs,
    );
    return (await checker.checkBook(bookId))!;
  }

  Future<LibraryBook> bookTitled(String title) async {
    final pending = <String?>[null];
    while (pending.isNotEmpty) {
      for (final item in await repo.listChildren(pending.removeLast())) {
        if (item is LibraryBook && item.title == title) return item;
        if (item is LibraryFolder) pending.add(item.id);
      }
    }
    throw StateError('No book "$title"');
  }

  Future<List<String>> outline([String? parentId, String prefix = '']) async {
    final lines = <String>[];
    for (final item in await repo.listChildren(parentId)) {
      lines.add('$prefix${item.title}@${item.sortOrder}');
      if (item is LibraryFolder) {
        lines.addAll(await outline(item.id, '$prefix${item.title}/'));
      }
    }
    return lines;
  }
}

/// Existence through the in-memory storage root.
final class _MemoryChecker implements FileExistenceChecker {
  _MemoryChecker(this._fs);

  final MemoryImportFileSystem _fs;

  @override
  Future<ExistenceReport?> check(
    List<String> paths, {
    ImportCancelToken? cancelToken,
  }) async {
    final missing = <String>{};
    for (final p in paths) {
      final info = await _fs.stat(p);
      if (info == null || !info.isFile) missing.add(p);
    }
    return ExistenceReport(missing: missing, workerName: null);
  }
}

/// The scenario's state.
final class _Scenario {
  _Scenario(LibraryWorld w) : target = _Device(w.db, w.repo, w.store);

  final _Device target;
  _Device? source;
  Uint8List? backup;
  BackupImportResult? result;
  String? before;
  Map<String, String> sourceIds = {};

  _Device get from => source ??= _Device.source();

  Future<void> dispose(LibraryWorld w) async {
    await source?.db.close();
    await w.dispose();
  }
}

_Scenario _of(ScenarioContext ctx) =>
    (ctx.state[_key] ??= _Scenario(LibraryWorld.of(ctx))) as _Scenario;

/// Runs [check] and always closes both libraries.
Future<void> _then(
  ScenarioContext ctx,
  Future<void> Function(_Scenario s) check,
) async {
  final s = _of(ctx);
  try {
    await check(s);
  } finally {
    await s.dispose(LibraryWorld.of(ctx));
  }
}

BackupImported _imported(_Scenario s) {
  final r = s.result;
  expect(r, isA<BackupImported>(), reason: '$r');
  return r! as BackupImported;
}

BackupRefusal _refused(_Scenario s) {
  final r = s.result;
  expect(r, isA<BackupImportRefused>(), reason: '$r');
  return (r! as BackupImportRefused).refusal;
}

Future<String> _snapshot(_Device d) async => jsonEncode({
  'outline': await d.outline(),
  'settings': await d.settings.readAll(),
  'progress': [
    for (final r in await d.db.select(d.db.progress).get()) r.toJson(),
  ],
});

/// Registers the backup import steps.
void registerLibraryBackupImportSteps(StepRegistry registry) {
  registry
    ..define('the user imports a backup and the audio files are present', (
      ctx,
      args,
    ) async {
      final s = _of(ctx);
      final d = s.target;
      final series = await d.repo.createFolder(title: 'Series');
      final one = await d.copiedBook('One', parentId: series.id);
      final two = await d.copiedBook('Two');
      await d.progress.setPosition(one.id, 4200);
      await d.progress.markFinished(two.id);
      await d.progress.flush();
      await d.settings.setString('theme_mode', 'dark');
      s.before = await _snapshot(d);
      final backup = await d.export();
      // Things change after the export ...
      await d.repo.move(two.id, newParentId: series.id, index: 0);
      await d.progress.setPosition(one.id, 1);
      await d.progress.markUnfinished(two.id);
      await d.progress.flush();
      await d.settings.setString('theme_mode', 'light');
      // ... and the user restores the backup over them.
      s.result = await d.import(backup, mode: BackupImportMode.replace);
    })
    ..define(
      'folders, order, progress and settings are restored and books are linked to their files',
      (ctx, args) => _then(ctx, (s) async {
        final result = _imported(s);
        final d = s.target;
        expect(await _snapshot(d), s.before);
        expect(await d.outline(), ['Series@0', 'Series/One@0', 'Two@1']);
        expect(result.reconnectedBookIds, ['book-one', 'book-two']);
        expect(result.missingBookIds, isEmpty);
        for (final id in result.reconnectedBookIds) {
          expect((await d.availability(id)).isAvailable, isTrue, reason: id);
        }
      }),
    );

  registry
    ..define('a backup entry has no matching audio file', (ctx, args) async {
      final s = _of(ctx);
      final src = s.from;
      final book = await src.copiedBook('Lost');
      await src.progress.setPosition(book.id, 5000);
      await src.progress.flush();
      // The new device has the library data but not the audio.
      s.result = await s.target.import(await src.export());
    })
    ..define(
      'the entry is restored as {string} with progress kept',
      (ctx, args) => _then(ctx, (s) async {
        final result = _imported(s);
        expect(args[0], 'File missing');
        expect(result.missingBookIds, ['book-lost']);
        final state = await s.target.availability('book-lost');
        expect(state.status, AvailabilityStatus.missing);
        final progress = await s.target.progress.getProgress('book-lost');
        expect(progress!.positionMs, 5000);
      }),
    );

  registry
    ..define('the chosen file is not a valid backup', (ctx, args) async {
      final s = _of(ctx);
      await s.target.copiedBook('Mine');
      s.before = await _snapshot(s.target);
      s.result = await s.target.import(
        utf8.encode('A shopping list, not a backup.'),
        mode: BackupImportMode.replace,
      );
    })
    ..define(
      'nothing changes and the user sees that the file is not a Golpo backup',
      (ctx, args) => _then(ctx, (s) async {
        final refusal = _refused(s);
        expect(refusal.kind, BackupRefusalKind.notABackup);
        expect(refusal.message, 'This file is not a Golpo backup.');
        expect(await _snapshot(s.target), s.before);
      }),
    );

  registry
    ..define('the backup was made by a newer format version', (
      ctx,
      args,
    ) async {
      final s = _of(ctx);
      await s.target.copiedBook('Mine');
      s.before = await _snapshot(s.target);
      final manifest = {
        'format': backupFormatName,
        'formatVersion': backupFormatVersion + 1,
        'sections': <Object?>[],
      };
      s.result = await s.target.import(
        buildZip([
          ZipFixtureEntry('manifest.json', utf8.encode(jsonEncode(manifest))),
        ]),
        mode: BackupImportMode.replace,
      );
    })
    ..define(
      'the import is refused with an update message',
      (ctx, args) => _then(ctx, (s) async {
        final refusal = _refused(s);
        expect(refusal.kind, BackupRefusalKind.newerVersion);
        expect(refusal.message, backupNewerVersionMessage);
        expect(refusal.message, contains('Update Golpo'));
        expect(await _snapshot(s.target), s.before);
      }),
    );

  registry
    ..define(
      'a backup of the same format version holds a section this app does not know',
      (ctx, args) async {
        final s = _of(ctx);
        final src = s.from;
        await src.copiedBook('Known');
        await src.settings.setString('theme_mode', 'dark');
        // A newer build registered "shelves"; this build does not know it.
        s.backup = await src.export(
          registry: BackupSectionRegistry()
            ..register(
              FunctionBackupSection(
                id: 'shelves',
                version: 1,
                export: (_) async => const BackupSectionExport({
                  'shelves': ['Favourites'],
                }),
              ),
            ),
        );
      },
    )
    ..define('the user imports it', (ctx, args) async {
      final s = _of(ctx);
      s.result = await s.target.import(s.backup!);
    })
    ..define(
      'the known data is restored, the unknown section is skipped and the user is told it was skipped',
      (ctx, args) => _then(ctx, (s) async {
        final result = _imported(s);
        expect(result.restoredBookIds, ['book-known']);
        expect(await s.target.outline(), ['Known@0']);
        expect(await s.target.settings.getString('theme_mode'), 'dark');
        expect([for (final x in result.skippedSections) x.id], ['shelves']);
        final notice = result.notices.where((n) => n.sectionId != null).single;
        expect(notice.kind, BackupImportNoticeKind.unknownSectionSkipped);
        expect(notice.sectionId, 'shelves');
        expect(notice.message, contains('skipped'));
      }),
    );

  final audio = List<int>.generate(4096, (i) => (i * 7) % 256);

  registry
    ..define('a backup holds a book linked to the document {string}', (
      ctx,
      args,
    ) async {
      final s = _of(ctx);
      final src = s.from;
      final name = args[0]! as String;
      src.document(name, audio, granted: true);
      final hashFs = MemoryImportFileSystem()..addFile('/h', audio);
      final book = await src.repo.createBook(
        NewBook(
          title: name.split('.').first,
          contentHash: await partialContentHash(hashFs, '/h', audio.length),
          files: [
            NewBookFile(
              relativePath: name,
              sizeBytes: audio.length,
              durationMs: 3600000,
              link: LinkedLocation(
                documentUri: _uri(name),
                grantUri: _uri(name),
                displayName: name,
                modifiedAt: DateTime.utc(2026),
              ),
            ),
          ],
        ),
      );
      await src.progress.setPosition(book.id, 90000);
      await src.progress.flush();
      s.backup = await src.export();
    })
    ..define(
      'Golpo holds access to the document {string} with the same size and content',
      (ctx, args) {
        _of(ctx).target.document(args[0]! as String, audio, granted: true);
      },
    )
    ..define('Golpo holds no access to the document {string}', (ctx, args) {
      // The file is still on the device, but the grant is gone (a reinstall).
      _of(ctx).target.document(args[0]! as String, audio, granted: false);
    })
    ..define('the user imports the backup', (ctx, args) async {
      final s = _of(ctx);
      s.result = await s.target.import(s.backup!);
    })
    ..define(
      'the book {string} is linked to the document {string} again',
      (ctx, args) => _then(ctx, (s) async {
        final result = _imported(s);
        final book = await s.target.bookTitled(args[0]! as String);
        expect(result.reconnectedBookIds, [book.id]);
        final part = (await s.target.repo.getBook(book.id))!.files.single;
        expect(part.link?.documentUri, _uri(args[1]! as String));
        expect((await s.target.availability(book.id)).isAvailable, isTrue);
      }),
    )
    ..define(
      'the book {string} is restored as {string} with progress kept',
      (ctx, args) => _then(ctx, (s) async {
        final result = _imported(s);
        expect(args[1], 'File missing');
        final book = await s.target.bookTitled(args[0]! as String);
        expect(result.missingBookIds, [book.id]);
        final state = await s.target.availability(book.id);
        expect(state.status, AvailabilityStatus.missing);
        expect(state.accessRemoved, isTrue);
        final progress = await s.target.progress.getProgress(book.id);
        expect(progress!.positionMs, 90000);
      }),
    );

  registry
    ..define('a backup is restored', (ctx, args) async {
      final s = _of(ctx);
      final src = s.from;
      final folder = await src.repo.createFolder(title: 'Shelf');
      for (final book in [
        await src.copiedBook('First', parentId: folder.id),
        await src.repo.createBook(const NewBook(title: 'Second')),
      ]) {
        s.sourceIds[book.title] = book.id;
      }
      s.sourceIds['Shelf'] = folder.id;
      s.result = await s.target.import(await src.export());
    })
    ..define(
      'books keep the identifiers they had when exported',
      (ctx, args) => _then(ctx, (s) async {
        _imported(s);
        for (final title in ['First', 'Second']) {
          final book = await s.target.bookTitled(title);
          expect(book.id, s.sourceIds[title], reason: title);
        }
        final shelf = (await s.target.repo.listChildren(null))
            .whereType<LibraryFolder>()
            .single;
        expect(shelf.id, s.sourceIds['Shelf']);
      }),
    );

  registry.define('the library is saved, loaded, exported or restored', (
    ctx,
    args,
  ) async {
    final s = _of(ctx);
    final w = LibraryWorld.of(ctx);
    await runUnderNetworkGuard(ctx, () async {
      final book = await s.target.copiedBook('Offline');
      await w.store.setPosition(book.id, 1000);
      await w.store.flush();
      await w.relaunch();
      final d = _Device(w.db, w.repo, w.store);
      d.fs.addFile('$_root/Books/${book.id}/Offline.mp3', [1, 2, 3]);
      expect(await d.outline(), ['Offline@0']);
      final backup = await d.export();
      s.result = await d.import(backup, mode: BackupImportMode.replace);
    });
    expect(_imported(s).reconnectedBookIds, ['book-offline']);
    await w.dispose();
  });
}
