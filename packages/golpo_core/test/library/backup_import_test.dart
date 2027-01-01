import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/testing.dart';
import 'package:golpo_core/library_backup_io.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../support/backup_test_support.dart';
import '../support/book_metadata_support.dart';
import '../support/import_test_file_systems.dart';
import '../support/zip_fixtures.dart';

const _root = '/data/golpo-root';
const _backupPath = '/in/golpo.backup.zip';
const _storage = StorageResolver(FixedStorageRoot(_root));

/// One device: a library database, its storage root and its grants.
final class _Device {
  _Device() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = LibraryDatabase(NativeDatabase.memory());
    repo = DriftLibraryRepository(db);
    progress = DriftProgressStore(db);
    settings = DriftSettingsStore(db);
    reader = FakeLinkedDocumentReader(access: docs);
  }

  late final LibraryDatabase db;
  late final DriftLibraryRepository repo;
  late final DriftProgressStore progress;
  late final DriftSettingsStore settings;
  final MemoryImportFileSystem fs = MemoryImportFileSystem();
  final FakeDocumentAccess docs = FakeDocumentAccess();
  late final FakeLinkedDocumentReader reader;

  Future<void> close() async {
    await progress.close();
    await db.close();
  }

  /// A book whose single part Golpo copied into its storage, with the file
  /// on disk when [onDisk].
  Future<LibraryBook> copiedBook(
    String id,
    String title, {
    String? parentId,
    bool onDisk = true,
    List<int> bytes = const [1, 2, 3, 4],
  }) async {
    if (onDisk) fs.addFile('$_root/Books/$id/$title.mp3', bytes);
    return repo.createBook(
      NewBook(
        id: id,
        title: title,
        parentId: parentId,
        contentHash: 'copied-hash-$id',
        files: [
          NewBookFile(
            relativePath: '$title.mp3',
            sizeBytes: bytes.length,
            durationMs: 60000,
          ),
        ],
        chapters: const [
          NewBookChapter(title: 'One', startMs: 0, endMs: 60000),
        ],
      ),
    );
  }

  /// Puts the document [name] holding [bytes] on the device, with a grant
  /// unless [granted] is false.
  void document(String name, List<int> bytes, {bool granted = true}) {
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

  /// A book linked to the document [name] (which must exist).
  Future<LibraryBook> linkedBook(String id, String name) async {
    final uri = _uri(name);
    final bytes = docs.documentBytes(uri)!;
    return repo.createBook(
      NewBook(
        id: id,
        title: name.split('.').first,
        contentHash: await _hashOf(bytes),
        files: [
          NewBookFile(
            relativePath: name,
            sizeBytes: bytes.length,
            durationMs: 3600000,
            link: LinkedLocation(
              documentUri: uri,
              grantUri: uri,
              displayName: name,
              modifiedAt: DateTime.utc(2026),
            ),
          ),
        ],
      ),
    );
  }

  BackupImporter importer({
    BackupSectionRegistry? registry,
    LibraryFeatureRegistry? features,
    WriteStepHook? hook,
    BackupImportLimits limits = const BackupImportLimits(),
  }) => BackupImporter(
    database: db,
    storage: _storage,
    fileSystem: fs,
    documents: docs,
    linkedReader: reader,
    registry: registry,
    features: features,
    progress: progress,
    inflater: createIoZipInflater,
    limits: limits,
    clock: () => DateTime.utc(2026, 12, 19),
    writeStepHook: hook,
  );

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
    ).export(BackupDestination(fileSystem: dest, path: '/out/b.zip'));
    expect(result, isA<BackupExported>());
    return dest.bytesOf('/out/b.zip');
  }

  Future<BackupImportResult> import(
    List<int> backup,
    BackupImportMode mode, {
    BackupSectionRegistry? registry,
    LibraryFeatureRegistry? features,
    WriteStepHook? hook,
    BackupImportLimits limits = const BackupImportLimits(),
  }) {
    final source = MemoryImportFileSystem()..addFile(_backupPath, backup);
    return importer(
      registry: registry,
      features: features,
      hook: hook,
      limits: limits,
    ).import(source, _backupPath, mode: mode);
  }

  /// Every row of the library tables, for "nothing changed" checks.
  Future<String> dump() async {
    final out = <String, Object?>{};
    for (final (table, order) in const [
      ('items', 'id'),
      ('book_parts', 'id'),
      ('chapters', 'id'),
      ('progress', 'book_id'),
      ('settings', 'key'),
      ('linked_grants', 'uri'),
    ]) {
      final rows = await db
          .customSelect('SELECT * FROM $table ORDER BY $order')
          .get();
      out[table] = [for (final r in rows) r.data];
    }
    return jsonEncode(out);
  }

  /// The tree as `title@order` lines, depth first.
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

String _uri(String name) => 'content://docs.test/document/$name';

Future<String> _hashOf(List<int> bytes) {
  final fs = MemoryImportFileSystem()..addFile('/h', bytes);
  return partialContentHash(fs, '/h', bytes.length);
}

BackupImported _imported(BackupImportResult r) {
  expect(r, isA<BackupImported>(), reason: '$r');
  return r as BackupImported;
}

BackupRefusal _refused(BackupImportResult r) {
  expect(r, isA<BackupImportRefused>(), reason: '$r');
  return (r as BackupImportRefused).refusal;
}

String _sha(List<int> bytes) => sha256.convert(bytes).toString();

/// A hand-made backup: [library], [progress], [settings] and [extra]
/// sections, with a correct manifest unless [manifest] edits it.
Uint8List _backup({
  List<Map<String, Object?>> items = const [],
  List<Map<String, Object?>> progress = const [],
  Map<String, String> settings = const {},
  Map<String, ({int version, Object? json})> optional = const {},
  void Function(Map<String, Object?> manifest)? manifest,
  List<ZipFixtureEntry> extra = const [],
  Map<String, List<int>> replaceBytes = const {},
}) {
  final docs = <String, List<int>>{
    'library': utf8.encode(jsonEncode({'items': items})),
    'progress': utf8.encode(jsonEncode({'progress': progress})),
    'settings': utf8.encode(jsonEncode({'settings': settings})),
    for (final MapEntry(:key, :value) in optional.entries)
      key: utf8.encode(jsonEncode(value.json)),
  };
  final sections = [
    for (final MapEntry(:key, :value) in docs.entries)
      {
        'attachments': <Object?>[],
        'entry': 'sections/$key.json',
        'id': key,
        'required': const {'library', 'progress', 'settings'}.contains(key),
        'sha256': _sha(value),
        'size': value.length,
        'version': optional[key]?.version ?? 1,
      },
  ];
  final m = <String, Object?>{
    'appVersion': 'test',
    'covers': <Object?>[],
    'createdAt': '2026-12-19T10:00:00.000Z',
    'format': 'golpo-backup',
    'formatVersion': 1,
    'schemaVersion': 3,
    'sections': sections,
  };
  manifest?.call(m);
  return buildZip([
    for (final MapEntry(:key, :value) in docs.entries)
      ZipFixtureEntry(
        'sections/$key.json',
        replaceBytes['sections/$key.json'] ?? value,
      ),
    ...extra,
    ZipFixtureEntry('manifest.json', utf8.encode(jsonEncode(m))),
  ]);
}

Map<String, Object?> _bookJson(
  String id,
  String title, {
  String? parentId,
  String? contentHash,
  List<Map<String, Object?>> files = const [],
}) => {
  'addedAt': '2026-01-02T03:04:05.000Z',
  'author': null,
  'chapters': <Object?>[],
  'contentHash': contentHash,
  'coverPath': null,
  'files': files,
  'id': id,
  'kind': 'book',
  'parentId': parentId,
  'sortOrder': 0,
  'sourceId': null,
  'sourceUrl': null,
  'title': title,
};

void main() {
  late _Device a;
  late _Device b;

  setUp(() {
    a = _Device();
    b = _Device();
  });
  tearDown(() async {
    await a.close();
    await b.close();
  });

  /// Device a: a folder with a copied book, a loose copied book, an empty
  /// folder, progress and settings.
  Future<Map<String, String>> seed(_Device d) async {
    final series = await d.repo.createFolder(title: 'Series');
    final one = await d.copiedBook('book-1', 'One', parentId: series.id);
    final two = await d.copiedBook('book-2', 'Two');
    final empty = await d.repo.createFolder(title: 'Empty');
    await d.progress.setPosition(one.id, 4200);
    await d.progress.setSpeed(one.id, 1.5);
    await d.progress.markFinished(two.id);
    await d.progress.flush();
    await d.settings.setString('theme_mode', 'dark');
    await d.settings.setString('book.book-1.edited', '["author"]');
    await d.settings.setString('book.book-1.bound', '{"sources":[]}');
    return {'series': series.id, 'empty': empty.id};
  }

  group('acquisition history stays out of backups (SRD-217)', () {
    var ids = 0;
    DriftAcquisitionAuditStore storeOf(_Device d) => DriftAcquisitionAuditStore(
      d.db,
      redact: (_, text) => text,
      newId: () => 'record-${++ids}',
    );

    Future<void> addDracula(_Device d) async {
      final store = storeOf(d);
      final attempt = await store.start(
        pluginId: 'mock-store',
        pluginName: 'Mock Store',
        sourceId: 'dracula',
        title: 'Dracula',
        creditCost: 1,
      );
      await store.complete(attempt.id, libraryBookId: 'book-1');
    }

    test('an export holds no acquisition record, even with history on the '
        'device', () async {
      await seed(a);
      await addDracula(a);
      expect(await storeOf(a).list(), hasLength(1));

      final zip = readZip(await a.export());

      expect(zip, isNotEmpty);
      for (final entry in zip.values) {
        expect(entry.name, isNot(contains('acquisition')), reason: entry.name);
        expect(entry.text, isNot(contains('Dracula')), reason: entry.name);
        expect(entry.text, isNot(contains('mock-store')), reason: entry.name);
      }
    });

    test('an import creates no acquisition record and keeps the history '
        'the device already has', () async {
      await seed(a);
      await addDracula(a);
      final backup = await a.export();
      await seed(b);
      expect(await storeOf(b).list(), isEmpty);

      await b.import(backup, BackupImportMode.replace);
      expect(await storeOf(b).list(), isEmpty);

      await a.import(backup, BackupImportMode.replace);
      expect(await storeOf(a).list(), hasLength(1));
    });
  });

  group('the play queue stays out of backups (PLY-315)', () {
    test('an export holds no queue, and an import leaves the device queue '
        'as it is', () async {
      await seed(a);
      await DriftPlayQueueStore(a.db).save(['book-2', 'book-1']);

      final backup = await a.export();
      final zip = readZip(backup);
      for (final entry in zip.values) {
        expect(entry.name, isNot(contains('queue')), reason: entry.name);
        expect(entry.text, isNot(contains('play_queue')), reason: entry.name);
      }
      expect(
        zip.keys.where((k) => k.startsWith('sections/')).toList()..sort(),
        [
          'sections/library.json',
          'sections/progress.json',
          'sections/settings.json',
        ],
      );

      await seed(b);
      await DriftPlayQueueStore(b.db).save(['book-1']);
      await b.import(backup, BackupImportMode.merge);
      expect(await DriftPlayQueueStore(b.db).load(), ['book-1']);
      // The backup format did not change.
      final manifest = jsonDecode(zip['manifest.json']!.text) as Map;
      expect(manifest['formatVersion'], 1);
    });
  });

  group('round trip', () {
    test('replace on the same device restores everything as it was', () async {
      await seed(a);
      final before = await a.dump();
      final backup = await a.export();
      // The library changes after the export.
      await a.repo.rename('book-1', 'Renamed');
      await a.progress.setPosition('book-1', 1);
      await a.progress.flush();

      final result = _imported(
        await a.import(backup, BackupImportMode.replace),
      );

      expect(result.restoredBookIds, ['book-1', 'book-2']);
      expect(result.foldersRestored, 2);
      expect(result.reconnectedBookIds, ['book-1', 'book-2']);
      expect(result.missingBookIds, isEmpty);
      expect(result.partsReconnected, 2);
      expect(result.progressRestored, 2);
      final after = jsonDecode(await a.dump()) as Map<String, Object?>;
      final expected = jsonDecode(before) as Map<String, Object?>;
      // Bound memory never travels in a backup, but replace keeps what the
      // library had for a book that is there again.
      expect(after, expected);
    });

    test('replace on a new device keeps ids, order, progress and settings, '
        'and copied books without their files are missing', () async {
      final ids = await seed(a);
      final backup = await a.export();
      b.fs.addFile('$_root/Books/book-1/One.mp3', [1, 2, 3, 4]);

      final result = _imported(
        await b.import(backup, BackupImportMode.replace),
      );

      expect(await b.outline(), [
        'Series@0',
        'Series/One@0',
        'Two@1',
        'Empty@2',
      ]);
      expect((await b.repo.getItem(ids['series']!))!.title, 'Series');
      expect(result.reconnectedBookIds, ['book-1']);
      expect(result.missingBookIds, ['book-2']);
      expect(result.partsMissing, 1);
      expect(
        result.notices.map((n) => n.kind),
        contains(BackupImportNoticeKind.filesMissing),
      );
      final one = (await b.progress.getProgress('book-1'))!;
      expect(one.positionMs, 4200);
      expect(one.speed, 1.5);
      expect((await b.progress.getProgress('book-2'))!.finished, isTrue);
      final book = (await b.repo.getBook('book-1'))!;
      expect(book.files.single.relativePath, 'One.mp3');
      expect(book.chapters.single.title, 'One');
      expect(await b.settings.getString('theme_mode'), 'dark');
      expect(await b.settings.getString('book.book-1.edited'), '["author"]');
      expect(await b.settings.getString('book.book-1.bound'), isNull);
    });

    test('merge adds the backup after the library; the library wins every '
        'conflict', () async {
      await seed(a);
      final backup = await a.export();

      final mine = await b.repo.createFolder(title: 'series '); // same name
      await b.copiedBook('book-1', 'Mine'); // same id
      final local = await b.copiedBook('local', 'Local');
      await b.progress.setPosition('book-1', 7);
      await b.progress.flush();
      await b.settings.setString('theme_mode', 'light');

      final result = _imported(await b.import(backup, BackupImportMode.merge));

      expect(result.restoredBookIds, ['book-2']);
      expect(result.booksAlreadyInLibrary, 1);
      expect(result.foldersRestored, 1); // "Empty"; "Series" is the same
      expect(result.settingsRestored, 0); // theme_mode is the library's
      expect(await b.outline(), [
        'series@0',
        'Mine@1',
        'Local@2',
        'Two@3',
        'Empty@4',
      ]);
      expect((await b.repo.getItem(mine.id))!.title, 'series');
      expect((await b.progress.getProgress('book-1'))!.positionMs, 7);
      expect(await b.settings.getString('theme_mode'), 'light');
      // Per-book memory of a book the import did not write stays out.
      expect(await b.settings.getString('book.book-1.edited'), isNull);
      expect(await b.repo.getItem(local.id), isNotNull);
    });

    test(
      'merge puts a book into the library folder of the same name',
      () async {
        final series = await a.repo.createFolder(title: 'Series');
        await a.copiedBook('in-series', 'Inside', parentId: series.id);
        final backup = await a.export();
        final mine = await b.repo.createFolder(title: 'SERIES');
        await b.copiedBook('mine', 'Mine', parentId: mine.id);

        _imported(await b.import(backup, BackupImportMode.merge));

        expect(await b.outline(), [
          'SERIES@0',
          'SERIES/Mine@0',
          'SERIES/Inside@1',
        ]);
      },
    );

    test(
      'merge skips a backup book whose audio the library already has',
      () async {
        await a.copiedBook('old-id', 'Same');
        final backup = await a.export();
        await b.repo.createBook(
          const NewBook(
            id: 'new-id',
            title: 'Same again',
            contentHash: 'copied-hash-old-id',
          ),
        );

        final result = _imported(
          await b.import(backup, BackupImportMode.merge),
        );

        expect(result.restoredBookIds, isEmpty);
        expect(result.booksAlreadyInLibrary, 1);
        expect(await b.outline(), ['Same again@0']);
      },
    );

    test('download network settings in a backup are ignored; the device keeps '
        'its own and the other settings still come back', () async {
      await seed(a);
      await a.settings.setString('downloads.wifiOnly', 'false');
      await a.settings.setString('downloads.network.org.golpo.x', 'wifi');
      final backup = await a.export();
      await b.settings.setString('downloads.wifiOnly', 'true');
      await b.settings.setString('downloads.network.org.golpo.x', 'any');

      await b.import(backup, BackupImportMode.replace);

      expect(await b.settings.getString('downloads.wifiOnly'), 'true');
      expect(
        await b.settings.getString('downloads.network.org.golpo.x'),
        'any',
      );
      expect(await b.settings.getString('theme_mode'), 'dark');
    });

    const tree =
        'content://com.android.externalstorage.documents/tree/primary%3AA';
    const ownTree =
        'content://com.android.externalstorage.documents/tree/primary%3AB';

    test('an export leaves the watched folder address and the per-install '
        'memory out, and names them in the manifest', () async {
      await seed(a);
      await a.settings.setString(watchedFolderTreeSettingKey, tree);
      await a.settings.setString('updates.etag', '"abc"');
      await a.settings.setString('download.handoff.key-1', 'book-1');

      final zip = readZip(await a.export());

      final settings =
          (jsonDecode(zip['sections/settings.json']!.text)
                  as Map<String, Object?>)['settings']!
              as Map<String, Object?>;
      expect(settings.keys, isNot(contains(watchedFolderTreeSettingKey)));
      expect(settings.keys, contains('theme_mode'));
      expect(settings.keys.where((k) => k.startsWith('updates.')), isEmpty);
      expect(
        settings.keys.where((k) => k.startsWith('download.handoff.')),
        isEmpty,
      );
      for (final entry in zip.values) {
        expect(entry.text, isNot(contains('content://')), reason: entry.name);
      }
      expect(
        zip['manifest.json']!.text,
        allOf(
          contains(watchedFolderTreeSettingKey),
          contains('updates.etag'),
          contains('download.handoff.key-1'),
        ),
      );
    });

    for (final mode in BackupImportMode.values) {
      test('${mode.name} import neither makes nor changes the choice to let a '
          'plugin contact any website (NET-103)', () async {
        const made = '${pluginAnyWebsiteSettingPrefix}org.example.made';
        const own = '${pluginAnyWebsiteSettingPrefix}org.example.own';
        final crafted = _backup(
          settings: {
            made: 'key:ed25519:theirs',
            own: 'key:ed25519:theirs',
            'theme_mode': 'dark',
          },
        );
        await b.settings.setString(own, 'key:ed25519:ours');

        await b.import(crafted, mode);

        expect(await b.settings.getString(made), isNull);
        expect(await b.settings.getString(own), 'key:ed25519:ours');
        // The archive itself was taken.
        expect(await b.settings.getString('theme_mode'), 'dark');
      });

      test('${mode.name} import ignores a watched folder address an older '
          'backup holds; the device keeps its own', () async {
        final legacy = _backup(
          settings: {
            watchedFolderTreeSettingKey: tree,
            'updates.not_before_ms': '99999999999999',
            'theme_mode': 'dark',
          },
        );
        await b.settings.setString(watchedFolderTreeSettingKey, ownTree);

        await b.import(legacy, mode);

        expect(
          await b.settings.getString(watchedFolderTreeSettingKey),
          ownTree,
        );
        expect(await b.settings.getString('updates.not_before_ms'), isNull);
        expect(await b.settings.getString('theme_mode'), 'dark');
      });

      test('${mode.name} import of an older backup leaves the watched folder '
          'unset on a device that had none', () async {
        final legacy = _backup(settings: {watchedFolderTreeSettingKey: tree});

        await b.import(legacy, mode);

        expect(await b.settings.getString(watchedFolderTreeSettingKey), isNull);
      });
    }

    test('the search history and the download queue stay out of backups, and '
        'an import leaves the device ones alone', () async {
      await seed(a);
      await a.db.customStatement(
        'INSERT INTO recent_searches (fold_key, query, last_used) '
        "VALUES ('zzfold', 'zzsecretquery', 1)",
      );
      final backup = await a.export();
      final zip = readZip(backup);
      for (final entry in zip.values) {
        expect(
          entry.text,
          isNot(contains('zzsecretquery')),
          reason: entry.name,
        );
        expect(entry.text, isNot(contains('recent_searches')));
        expect(entry.text, isNot(contains('download_files')));
      }
      expect(
        zip.keys.where((k) => k.startsWith('sections/')).toList()..sort(),
        [
          'sections/library.json',
          'sections/progress.json',
          'sections/settings.json',
        ],
      );

      await b.db.customStatement(
        'INSERT INTO recent_searches (fold_key, query, last_used) '
        "VALUES ('own', 'own query', 2)",
      );
      await b.import(backup, BackupImportMode.replace);
      final rows = await b.db
          .customSelect('SELECT query FROM recent_searches')
          .get();
      expect(rows.map((r) => r.read<String>('query')), ['own query']);
    });

    test('replace removes what the backup does not hold, but no file and no '
        'setting the backup lacks', () async {
      await a.copiedBook('kept', 'Kept');
      final backup = await a.export();
      await b.copiedBook('gone', 'Gone');
      await b.settings.setString('plugin.apiToken', 'secret');
      await b.settings.setString('book.gone.edited', '["cover"]');
      final deleted = <String>[];
      final features = LibraryFeatureRegistry()
        ..register(
          LibraryFeature(
            id: 'probe',
            steps: const [],
            onBookDeleted: (db, id) async => deleted.add(id),
          ),
        );

      _imported(
        await b.import(backup, BackupImportMode.replace, features: features),
      );

      expect(await b.outline(), ['Kept@0']);
      expect(deleted, ['gone']);
      expect(b.fs.filesUnder('$_root/Books/gone'), isNotEmpty);
      expect(await b.settings.getString('plugin.apiToken'), 'secret');
      expect(await b.settings.getString('book.gone.edited'), isNull);
    });

    test('covers are restored when missing and never overwritten', () async {
      final book = await a.copiedBook('c1', 'Covered');
      final other = await a.copiedBook('c2', 'Other');
      for (final id in [book.id, other.id]) {
        a.fs.addFile('$_root/Covers/$id.jpg', [0xFF, 0xD8, id.length]);
        await a.repo.fillMissingDetails(id, coverPath: 'Covers/$id.jpg');
      }
      final backup = await a.export();
      b.fs.addFile('$_root/Covers/c2.jpg', [9, 9]);

      final result = _imported(
        await b.import(backup, BackupImportMode.replace),
      );

      expect(result.coversRestored, 1);
      expect(b.fs.filesUnder('$_root/Covers'), hasLength(2));
      expect(
        ((await b.repo.getItem('c1'))! as LibraryBook).coverPath,
        'Covers/c1.jpg',
      );
    });
  });

  group('listening history', () {
    const played = [PlayedSpan(0, 20000), PlayedSpan(30000, 45000)];

    for (final mode in BackupImportMode.values) {
      test('${mode.name} brings back what was played and the answer', () async {
        final book = await a.copiedBook('p1', 'Played');
        await a.copiedBook('p2', 'Asked');
        await a.copiedBook('p3', 'New');
        await a.progress.setPosition(book.id, 45000, played: played);
        await a.progress.answerHeardBefore('p2', heard: false, upToMs: 9);

        _imported(await b.import(await a.export(), mode));

        expect(await b.progress.playedSpans('p1'), played);
        expect(await b.progress.heardBefore('p1'), isNull);
        expect(await b.progress.playedSpans('p2'), isEmpty);
        expect(await b.progress.heardBefore('p2'), isFalse);
        expect(await b.progress.playedSpans('p3'), isEmpty);
      });
    }

    test('merge leaves the history of a book that is there', () async {
      await a.copiedBook('p1', 'Played');
      await a.progress.setPosition('p1', 45000, played: played);
      await b.copiedBook('p1', 'Played');
      _imported(await b.import(await a.export(), BackupImportMode.merge));
      expect(await b.progress.playedSpans('p1'), isEmpty);
    });

    test('summaries and names are not in a backup', () async {
      await a.copiedBook('p1', 'Played');
      await a.db
          .into(a.db.bookSummaries)
          .insert(
            BookSummariesCompanion.insert(
              bookId: 'p1',
              kind: SummaryKind.storySoFar.name,
              subject: '',
              audioChapter: 0,
              textChapter: 0,
              blockEnd: 1,
              model: 'secret-model',
              fingerprint: 'f',
              body: 'secret-body',
              createdAt: DateTime.utc(2026),
            ),
          );
      await a.db
          .into(a.db.chapterNameRows)
          .insert(
            ChapterNameRowsCompanion.insert(
              bookId: 'p1',
              textChapter: 0,
              audioChapter: 0,
              blockEnd: 1,
              model: 'secret-model',
              fingerprint: 'f',
              body: 'secret-names',
              createdAt: DateTime.utc(2026),
            ),
          );
      await a.db
          .into(a.db.joinedNameRows)
          .insert(
            JoinedNameRowsCompanion.insert(
              bookId: 'p1',
              model: 'secret-model',
              fingerprint: 'f',
              body: 'secret-list',
              createdAt: DateTime.utc(2026),
            ),
          );
      final zip = readZip(await a.export());
      for (final e in zip.values) {
        expect(e.text, isNot(contains('secret-')), reason: e.name);
      }
    });

    test('a backup made before it existed restores without it, and '
        'unreadable stretches are left out', () async {
      final backup = _backup(
        items: [_bookJson('old', 'Old'), _bookJson('odd', 'Odd')],
        progress: [
          {'bookId': 'old', 'positionMs': 500, 'finished': false},
          {
            'bookId': 'odd',
            'positionMs': 500,
            'finished': false,
            'heardBefore': 'yes',
            'played': [
              [5, 1],
              [-1, 5],
              ['a', 2],
              [1],
              7,
              [5000, 9000],
              [1000, 6000],
            ],
          },
        ],
      );
      _imported(await b.import(backup, BackupImportMode.merge));
      expect((await b.progress.getProgress('old'))!.positionMs, 500);
      expect(await b.progress.playedSpans('old'), isEmpty);
      expect(await b.progress.playedSpans('odd'), const [
        PlayedSpan(1000, 9000),
      ]);
      expect(await b.progress.heardBefore('odd'), isNull);
    });
  });

  group('details of a book', () {
    const plugin = DetailSource.plugin('org.example.meta');

    for (final mode in BackupImportMode.values) {
      test('${mode.name} brings every detail back with its source', () async {
        final book = await a.copiedBook('d1', 'Detailed');
        await a.copiedBook('d2', 'Plain');
        await a.repo.updateBookDetails(
          book.id,
          publisher: const FieldChange('Mine'),
          description: const FieldChange(null),
        );
        await a.repo.fillMissingDetails(
          book.id,
          details: const BookDetailValues(
            narrators: ['Ann', 'Bo'],
            series: BookSeries('Saga', '1-3'),
          ),
          source: const DetailSource.file(),
        );
        await a.repo.fillMissingDetails(
          book.id,
          author: 'Writer',
          coverPath: 'Covers/d1.jpg',
          details: const BookDetailValues(
            description: 'never',
            releaseDate: '1999',
            language: 'en',
            isbn: '9780306406157',
          ),
          source: plugin,
        );
        final before = describeMetadata(await a.repo.getMetadata('d1'));
        expect(before, hasLength(MissingDetail.values.length));
        expect(before['description'], 'cleared @ user');

        _imported(await b.import(await a.export(), mode));

        expect(describeMetadata(await b.repo.getMetadata('d1')), before);
        expect(describeMetadata(await b.repo.getMetadata('d2')), isEmpty);
        expect(
          await b.repo.fillMissingDetails(
            'd1',
            details: const BookDetailValues(description: 'again'),
            source: plugin,
          ),
          isEmpty,
        );
        expect(await b.repo.removePluginDetails('org.example.meta'), [
          'Covers/d1.jpg',
        ]);
      });
    }

    test('a backup made before they existed restores without them', () async {
      final old = _backup(
        items: [
          {..._bookJson('old', 'Old'), 'author': 'Someone'},
        ],
      );
      _imported(await b.import(old, BackupImportMode.merge));
      final m = (await b.repo.getMetadata('old'))!;
      expect((m.author.value, m.author.source), ('Someone', null));
      expect(describeMetadata(m), hasLength(1));
    });

    test(
      'details this version cannot read are left out, long ones are cut',
      () async {
        final backup = _backup(
          items: [
            {
              ..._bookJson('x', 'X'),
              'details': {
                'awards': {'origin': 'file', 'value': 'Best'},
                'author': {'origin': 'plugin', 'pluginId': 'p'},
                'publisher': {'origin': 'guess', 'value': 'P'},
                'language': {'origin': 'plugin', 'value': 'en'},
                'isbn': {'origin': 'file', 'value': 12},
                'series': {'origin': 'file', 'value': 'Saga'},
                'releaseDate': {'origin': 'file'},
                'narrators': 'Ann',
                'description': {
                  'origin': 'file',
                  'value': 'x' * (BookDetailLimits.maxDescriptionLength + 1),
                },
              },
            },
          ],
        );
        _imported(await b.import(backup, BackupImportMode.merge));
        final m = (await b.repo.getMetadata('x'))!;
        expect(describeMetadata(m).keys, ['description']);
        expect(
          m.description.value,
          hasLength(BookDetailLimits.maxDescriptionLength),
        );
      },
    );
  });

  group('refusals leave the library unchanged', () {
    Future<BackupRefusal> refuse(List<int> bytes) async {
      await b.copiedBook('mine', 'Mine');
      await b.settings.setString('theme_mode', 'light');
      final before = await b.dump();
      final refusal = _refused(await b.import(bytes, BackupImportMode.replace));
      expect(await b.dump(), before);
      return refusal;
    }

    test('a file that is not a zip', () async {
      final r = await refuse(utf8.encode('just some text, not a backup'));
      expect(r.kind, BackupRefusalKind.notABackup);
      expect(r.message, 'This file is not a Golpo backup.');
    });

    test('a zip without a manifest', () async {
      final r = await refuse(
        buildZip([ZipFixtureEntry('notes.txt', utf8.encode('hello'))]),
      );
      expect(r.kind, BackupRefusalKind.notABackup);
    });

    test('a manifest of another format', () async {
      final r = await refuse(_backup(manifest: (m) => m['format'] = 'other'));
      expect(r.kind, BackupRefusalKind.notABackup);
    });

    test('corrupt JSON', () async {
      final bad = utf8.encode('{"items": [');
      final r = await refuse(
        _backup(
          manifest: (m) {
            final s = (m['sections']! as List).first as Map<String, Object?>;
            s['sha256'] = _sha(bad);
            s['size'] = bad.length;
          },
          replaceBytes: {'sections/library.json': bad},
        ),
      );
      expect(r.kind, BackupRefusalKind.notABackup);
    });

    test('a section that does not match its hash', () async {
      final r = await refuse(
        _backup(
          replaceBytes: {'sections/library.json': utf8.encode('{"items":[ ]}')},
        ),
      );
      expect(r.kind, BackupRefusalKind.notABackup);
    });

    test('a corrupt archive', () async {
      final good = await a.export();
      final r = await refuse(good.sublist(0, good.length - 30));
      expect(r.kind, BackupRefusalKind.notABackup);
    });

    test('an item in a folder the backup does not hold', () async {
      final r = await refuse(
        _backup(items: [_bookJson('x', 'Lost', parentId: 'nowhere')]),
      );
      expect(r.kind, BackupRefusalKind.notABackup);
    });

    test('a newer format version, with the update message', () async {
      final r = await refuse(_backup(manifest: (m) => m['formatVersion'] = 2));
      expect(r.kind, BackupRefusalKind.newerVersion);
      expect(r.foundFormatVersion, 2);
      expect(
        r.message,
        'This backup was made by a newer version of Golpo. Update Golpo to '
        'restore it.',
      );
    });

    test('an unknown required section is from a newer version', () async {
      final r = await refuse(
        _backup(
          optional: {'shelves': (version: 1, json: <Object?>[])},
          manifest: (m) {
            for (final s
                in (m['sections']! as List).cast<Map<String, Object?>>()) {
              if (s['id'] == 'shelves') s['required'] = true;
            }
          },
        ),
      );
      expect(r.kind, BackupRefusalKind.newerVersion);
    });

    test('a file that does not exist', () async {
      final r = _refused(
        await b.importer().import(
          MemoryImportFileSystem(),
          '/nope.zip',
          mode: BackupImportMode.merge,
        ),
      );
      expect(r.kind, BackupRefusalKind.unreadable);
    });
  });

  group('hostile archives', () {
    test('an entry name that climbs out', () async {
      final r = _refused(
        await b.import(
          _backup(extra: [ZipFixtureEntry('../evil.json', utf8.encode('{}'))]),
          BackupImportMode.merge,
        ),
      );
      expect(r.kind, BackupRefusalKind.notABackup);
      expect(r.detail, contains('unsafe name'));
    });

    test('an absolute entry name', () async {
      final r = _refused(
        await b.import(
          _backup(extra: [ZipFixtureEntry('/etc/passwd', utf8.encode('x'))]),
          BackupImportMode.merge,
        ),
      );
      expect(r.kind, BackupRefusalKind.notABackup);
    });

    test('a section larger than the limit', () async {
      final r = _refused(
        await b.import(
          _backup(settings: {'big': 'x' * 5000}),
          BackupImportMode.merge,
          limits: const BackupImportLimits(maxSectionBytes: 4096),
        ),
      );
      expect(r.kind, BackupRefusalKind.notABackup);
      expect(r.detail, contains('larger than'));
    });

    test('a zip bomb is refused by its compression ratio', () async {
      final zeros = Uint8List(4 * 1024 * 1024);
      final r = _refused(
        await b.import(
          _backup(
            optional: {'padding': (version: 1, json: 'x')},
            replaceBytes: {'sections/padding.json': zeros},
            manifest: (m) {
              for (final s
                  in (m['sections']! as List).cast<Map<String, Object?>>()) {
                if (s['id'] == 'padding') {
                  s['sha256'] = _sha(zeros);
                  s['size'] = zeros.length;
                }
              }
            },
          ),
          BackupImportMode.merge,
        ),
      );
      expect(r.kind, BackupRefusalKind.notABackup);
      expect(r.detail, contains('expands more than'));
    });

    test('a manifest that names an entry outside its section', () async {
      final r = _refused(
        await b.import(
          _backup(
            manifest: (m) {
              final s = (m['sections']! as List).first as Map<String, Object?>;
              s['entry'] = 'sections/progress.json';
            },
          ),
          BackupImportMode.merge,
        ),
      );
      expect(r.kind, BackupRefusalKind.notABackup);
    });

    test('a cover path outside Covers/ writes nothing', () async {
      final cover = [0xFF, 0xD8];
      final book = _bookJson(
        'x',
        'Sneaky',
        files: [
          {
            'durationMs': 1,
            'id': 'p',
            'index': 0,
            'relativePath': 'a.mp3',
            'sizeBytes': 2,
          },
        ],
      )..['coverPath'] = 'Books/x/a.mp3';
      final result = _imported(
        await b.import(
          _backup(
            items: [book],
            extra: [ZipFixtureEntry('covers/x.mp3', cover)],
            manifest: (m) => m['covers'] = [
              {
                'bookId': 'x',
                'entry': 'covers/x.mp3',
                'sha256': _sha(cover),
                'size': cover.length,
              },
            ],
          ),
          BackupImportMode.merge,
        ),
      );
      expect(result.coversRestored, 0);
      expect(b.fs.filesUnder('$_root/Books'), isEmpty);
      expect(result.missingBookIds, ['x']);
    });
  });

  group('linked books (design L4)', () {
    final audio = List<int>.generate(3000, (i) => i % 251);

    Future<Uint8List> linkedBackup() async {
      a.document('story.m4b', audio);
      await a.linkedBook('story-id', 'story.m4b');
      await a.progress.setPosition('story-id', 90000);
      await a.progress.flush();
      return a.export();
    }

    Future<BookFile> partOf(_Device d) async =>
        (await d.repo.getBook('story-id'))!.files.single;

    test('grant held, same size and content: linked again', () async {
      final backup = await linkedBackup();
      b.document('story.m4b', audio);

      final result = _imported(
        await b.import(backup, BackupImportMode.replace),
      );

      expect(result.reconnectedBookIds, ['story-id']);
      expect((await partOf(b)).link?.documentUri, _uri('story.m4b'));
      final grants = await b.db.select(b.db.linkedGrants).get();
      expect(grants.single.uri, _uri('story.m4b'));
    });

    test(
      'no grant: restored as missing with its reference and progress',
      () async {
        final backup = await linkedBackup();
        b.document('story.m4b', audio, granted: false);

        final result = _imported(
          await b.import(backup, BackupImportMode.replace),
        );

        expect(result.missingBookIds, ['story-id']);
        expect((await partOf(b)).link?.documentUri, _uri('story.m4b'));
        expect((await b.progress.getProgress('story-id'))!.positionMs, 90000);
        expect(await b.db.select(b.db.linkedGrants).get(), isEmpty);
        final availability = LibraryAvailability(
          b.repo,
          _storage,
          scanChecker: _NothingOnDisk(),
          documents: b.docs,
        );
        final state = await availability.checkBook('story-id');
        expect(state!.missingFileIndexes, [0]);
      },
    );

    test('document gone: restored as missing', () async {
      final backup = await linkedBackup();
      b.docs.seedGrant(_uri('story.m4b'));

      final result = _imported(
        await b.import(backup, BackupImportMode.replace),
      );

      expect(result.missingBookIds, ['story-id']);
      expect((await partOf(b)).link, isNotNull);
    });

    test(
      'only in iCloud: keeps its reference, whatever size is known',
      () async {
        final backup = await linkedBackup();
        b.docs
          ..addDocument(
            _uri('story.m4b'),
            displayName: 'story.m4b',
            downloaded: false,
          )
          ..seedGrant(_uri('story.m4b'));

        await b.import(backup, BackupImportMode.replace);

        expect((await partOf(b)).link?.documentUri, _uri('story.m4b'));
        expect((await b.progress.getProgress('story-id'))!.positionMs, 90000);
      },
    );

    test('changed size: restored as missing without the reference', () async {
      final backup = await linkedBackup();
      b.document('story.m4b', [...audio, 1, 2, 3]);

      final result = _imported(
        await b.import(backup, BackupImportMode.replace),
      );

      expect(result.missingBookIds, ['story-id']);
      final part = await partOf(b);
      expect(part.link, isNull);
      expect(part.relativePath, 'story.m4b');
      expect((await b.progress.getProgress('story-id'))!.positionMs, 90000);
      final availability = LibraryAvailability(
        b.repo,
        _storage,
        scanChecker: _NothingOnDisk(),
        documents: b.docs,
      );
      expect((await availability.checkBook('story-id'))!.missingFileIndexes, [
        0,
      ]);
    });

    test('same size, changed content: restored as missing', () async {
      final backup = await linkedBackup();
      b.document('story.m4b', [for (final x in audio) 255 - x]);

      final result = _imported(
        await b.import(backup, BackupImportMode.replace),
      );

      expect(result.missingBookIds, ['story-id']);
      expect((await partOf(b)).link, isNull);
    });

    test('by hash: replace adopts the links of a library book with the same '
        'audio', () async {
      final backup = await linkedBackup();
      b.document('story-again.m4b', audio);
      await b.linkedBook('other-id', 'story-again.m4b');

      final result = _imported(
        await b.import(backup, BackupImportMode.replace),
      );

      expect(result.reconnectedBookIds, ['story-id']);
      expect(await b.repo.getItem('other-id'), isNull);
      expect((await partOf(b)).link?.documentUri, _uri('story-again.m4b'));
    });
  });

  group('optional sections', () {
    test(
      'an unknown section is skipped with a notice and the rest restored',
      () async {
        final backup = _backup(
          items: [_bookJson('x', 'Known')],
          optional: {
            'shelves': (version: 1, json: {'a': 1}),
          },
        );

        final result = _imported(
          await b.import(backup, BackupImportMode.merge),
        );

        expect(result.restoredBookIds, ['x']);
        expect(result.skippedSections.single.id, 'shelves');
        expect(
          result.notices.single.kind,
          BackupImportNoticeKind.unknownSectionSkipped,
        );
      },
    );

    test('a registered section restores with the restored book ids', () async {
      final seen = <Object?>[];
      final registry = BackupSectionRegistry()
        ..register(
          FunctionBackupSection(
            id: 'bookmarks',
            version: 2,
            export: (_) async => const BackupSectionExport(null),
            restore: (data, context) async {
              seen
                ..add(data.json)
                ..add(data.version)
                ..add(context.restoredBookIds)
                ..add(context.mode);
            },
          ),
        );
      final backup = _backup(
        items: [_bookJson('x', 'Known')],
        optional: {
          'bookmarks': (version: 1, json: {'b': 2}),
        },
      );

      final result = _imported(
        await b.import(backup, BackupImportMode.merge, registry: registry),
      );

      expect(result.restoredSections, ['bookmarks']);
      expect(seen, [
        {'b': 2},
        1,
        {'x'},
        BackupImportMode.merge,
      ]);
    });

    test(
      'a failing section is undone and reported; the core is restored',
      () async {
        final registry = BackupSectionRegistry()
          ..register(
            FunctionBackupSection(
              id: 'bookmarks',
              version: 1,
              export: (_) async => const BackupSectionExport(null),
              restore: (data, context) async {
                await context.database.customStatement(
                  "INSERT INTO settings (key, value) VALUES ('bm.probe', '1')",
                );
                throw StateError('bookmarks broke');
              },
            ),
          )
          ..register(
            FunctionBackupSection(
              id: 'playback',
              version: 1,
              export: (_) async => const BackupSectionExport(null),
            ),
          );
        final backup = _backup(
          items: [_bookJson('x', 'Known')],
          optional: {
            'bookmarks': (version: 1, json: 1),
            'playback': (version: 1, json: 1),
            'future': (version: 9, json: 1),
          },
        );

        final result = _imported(
          await b.import(backup, BackupImportMode.merge, registry: registry),
        );

        expect(result.restoredBookIds, ['x']);
        expect(await b.settings.getString('bm.probe'), isNull);
        expect(
          {for (final n in result.notices) n.sectionId: n.kind},
          {
            'bookmarks': BackupImportNoticeKind.sectionFailed,
            'future': BackupImportNoticeKind.unknownSectionSkipped,
            'playback': BackupImportNoticeKind.sectionNotRestorable,
          },
        );
      },
    );

    test('a section of a newer version is skipped', () async {
      final registry = BackupSectionRegistry()
        ..register(
          FunctionBackupSection(
            id: 'bookmarks',
            version: 1,
            export: (_) async => const BackupSectionExport(null),
            restore: (_, _) async => fail('must not run'),
          ),
        );
      final result = _imported(
        await b.import(
          _backup(optional: {'bookmarks': (version: 2, json: 1)}),
          BackupImportMode.merge,
          registry: registry,
        ),
      );
      expect(
        result.notices.single.kind,
        BackupImportNoticeKind.sectionNewerVersion,
      );
    });
  });

  group('atomicity', () {
    for (final step in [
      'library-cleared',
      'items-inserted',
      'progress-inserted',
      'settings-inserted',
      'sections-restored',
    ]) {
      test('a failure after $step leaves the library as it was', () async {
        await seed(a);
        a.fs.addFile('$_root/Covers/book-2.jpg', [0xFF, 0xD8, 1]);
        await a.repo.fillMissingDetails(
          'book-2',
          coverPath: 'Covers/book-2.jpg',
        );
        final backup = await a.export();
        await b.copiedBook('mine', 'Mine');
        await b.settings.setString('theme_mode', 'light');
        final before = await b.dump();

        final result = await b.import(
          backup,
          BackupImportMode.replace,
          hook: (s) {
            if (s == step) throw StateError('disk failed after $s');
          },
        );

        expect(result, isA<BackupImportFailed>());
        expect(await b.dump(), before);
        expect(b.fs.filesUnder('$_root/Covers'), isEmpty);
      });
    }
  });

  test('a backup the exporter wrote without compression is read too', () async {
    await seed(a);
    final dest = CaptureFileSystem();
    await BackupExporter(
      library: a.repo,
      progress: a.progress,
      settings: a.settings,
      storage: _storage,
      sourceFileSystem: a.fs,
      now: () => DateTime.utc(2026),
      appVersion: 'test',
      schemaVersion: 3,
    ).export(BackupDestination(fileSystem: dest, path: '/o.zip'));
    final source = MemoryImportFileSystem()
      ..addFile(_backupPath, dest.bytesOf('/o.zip'));
    final importer = BackupImporter(
      database: b.db,
      storage: _storage,
      fileSystem: b.fs,
    );
    final result = _imported(
      await importer.import(source, _backupPath, mode: BackupImportMode.merge),
    );
    expect(result.restoredBookIds, ['book-1', 'book-2']);
  });
}

/// A disk with no copied files.
final class _NothingOnDisk implements FileExistenceChecker {
  @override
  Future<ExistenceReport?> check(
    List<String> paths, {
    ImportCancelToken? cancelToken,
  }) async => ExistenceReport(missing: paths.toSet(), workerName: null);
}
