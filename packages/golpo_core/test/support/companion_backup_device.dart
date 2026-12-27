/// A device for the `companionTexts` backup section tests and steps: a
/// file-backed library (the section registered through
/// [companionLibraryFeature]), a real text service over a temporary storage
/// root, and the backup exporter and importer over an in-memory file system
/// (add-companion-texts task 1.11).
library;

import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/testing.dart';
import 'package:golpo_core/library_backup_io.dart';
import 'package:golpo_core/library_db_io.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
import 'backup_test_support.dart';
import 'companion_link_world.dart' show BookDataCounts;
import 'fake_text_converter.dart';
import 'import_test_file_systems.dart';

const _root = '/data/golpo-root';
const _path = '/in/golpo.backup.zip';
const _storage = StorageResolver(FixedStorageRoot(_root));

/// One device.
final class CompanionBackupDevice {
  CompanionBackupDevice()
    : _dir = Directory.systemTemp.createTempSync('golpo_ctb_') {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    features = LibraryFeatureRegistry()
      ..register(companionLibraryFeature(database: () => db));
    db = openLibraryDatabase(
      '${_dir.path}/library.sqlite',
      features: features,
      executor: NativeDatabase.new,
    );
    repo = DriftLibraryRepository(db, features: features);
    progress = DriftProgressStore(db);
    Directory(storage).createSync();
    service = CompanionTextService(
      database: db,
      pipeline: TextIngestPipeline(
        fileSystem: const IoImportFileSystem(),
        storageRoot: FixedStorageRoot(storage),
        worker: InProcessTextIngestWorker(
          fileSystem: const IoImportFileSystem(),
          inflater: createIoZipInflater,
          converter: FakeTextConverter(),
        ),
      ),
      fileSystem: const IoImportFileSystem(),
      storageRoot: FixedStorageRoot(storage),
    );
  }

  final Directory _dir;
  late final LibraryFeatureRegistry features;
  late final LibraryDatabase db;
  late final DriftLibraryRepository repo;
  late final DriftProgressStore progress;
  late final CompanionTextService service;
  final MemoryImportFileSystem fs = MemoryImportFileSystem();
  final FakeDocumentAccess docs = FakeDocumentAccess();

  /// A second connection to the same database file, as a restarted app
  /// opens it (the first one stays open).
  LibraryDatabase reopenDatabase() => openLibraryDatabase(
    '${_dir.path}/library.sqlite',
    features: features,
    executor: NativeDatabase.new,
  );

  /// The real storage root of the text service.
  String get storage => '${_dir.path}/storage';

  Future<void> close() async {
    await progress.close();
    await db.close();
    _dir.deleteSync(recursive: true);
  }

  /// A book whose audio is on the device.
  Future<void> book(String id, {String? hash}) async {
    fs.addFile('$_root/Books/$id/$id.mp3', [1, 2, 3]);
    await repo.createBook(
      NewBook(
        id: id,
        title: id,
        contentHash: hash ?? 'hash-$id',
        files: [
          NewBookFile(relativePath: '$id.mp3', sizeBytes: 3, durationMs: 60000),
        ],
      ),
    );
  }

  List<int> fixture(String name) => File(
    '${findRepoRoot().path}/packages/golpo_core/test/fixtures/companion/$name',
  ).readAsBytesSync();

  Future<TextFileSource> pick(String name, List<int> bytes) async {
    final path = '${_dir.path}/picked/$name';
    File(path)
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes);
    return (await TextFileSource.stat(const IoImportFileSystem(), path))!;
  }

  /// Links the sample EPUB (or [bytes]) to [bookId]; returns the link.
  Future<CompanionTextLink> link(
    String bookId, {
    List<int>? bytes,
    TextSourceKind kind = TextSourceKind.device,
    String? pluginId,
    String? pluginItemId,
  }) async {
    final source = await pick(
      '$bookId.epub',
      bytes ?? fixture('sample-book.epub'),
    );
    final out = await service
        .link(
          source,
          bookId: bookId,
          sourceKind: kind,
          pluginId: pluginId,
          pluginItemId: pluginItemId,
        )
        .outcome;
    expect(out, isA<CompanionLinked>(), reason: '$out');
    return (out as CompanionLinked).link;
  }

  /// A text row without any file (as a restore leaves it).
  Future<void> insertText(
    String id, {
    String? bookId,
    String source = 'device',
    String? pluginId,
    String? pluginItemId,
    String? sha,
  }) => db
      .into(db.companionTexts)
      .insert(
        CompanionTextsCompanion.insert(
          id: id,
          bookId: Value(bookId),
          format: 'epub',
          title: 'Text $id',
          sourceKind: source,
          pluginId: Value(pluginId),
          pluginItemId: Value(pluginItemId),
          size: 1234,
          sha256: sha ?? _fakeSha(id),
          convertedVersion: 1,
          importedAt: DateTime.utc(2026, 1, 1),
        ),
      );

  /// Manual matches (one auto too), a correction point and a position.
  Future<void> seed(String bookId) async {
    for (var i = 0; i < 2; i++) {
      await db
          .into(db.textChapterMatches)
          .insert(
            TextChapterMatchesCompanion.insert(
              bookId: bookId,
              audioChapterIndex: i,
              textChapterIndex: Value(i),
              origin: i == 0 ? 'auto' : 'manual',
              confidence: 0.9,
            ),
          );
    }
    await db
        .into(db.textReadingPositions)
        .insert(
          TextReadingPositionsCompanion.insert(
            bookId: bookId,
            textChapter: 1,
            blockIndex: 2,
            updatedAt: DateTime.utc(2026, 1, 2),
          ),
        );
    await db
        .into(db.textCorrectionPoints)
        .insert(
          TextCorrectionPointsCompanion.insert(
            bookId: bookId,
            audioChapterId: '0',
            audioMs: 1000,
            textBlock: 1,
            wordOffset: 10,
            createdAt: DateTime.utc(2026, 1, 3),
          ),
        );
  }

  /// `matches/corrections/positions` counts of a book.
  Future<BookDataCounts> data(String bookId) async => (
    matches: (await (db.select(
      db.textChapterMatches,
    )..where((t) => t.bookId.equals(bookId))).get()).length,
    positions: (await (db.select(
      db.textReadingPositions,
    )..where((t) => t.bookId.equals(bookId))).get()).length,
    corrections: (await (db.select(
      db.textCorrectionPoints,
    )..where((t) => t.bookId.equals(bookId))).get()).length,
  );

  Future<List<CompanionTextRow>> textRows() =>
      (db.select(db.companionTexts)).get();

  BackupSectionRegistry get registry {
    final r = BackupSectionRegistry();
    features.registerBackupSections(r);
    return r;
  }

  Future<List<int>> export({
    BackupSectionRegistry? sections,
    int schemaVersion = LibraryDatabase.currentSchemaVersion,
  }) async {
    final dest = CaptureFileSystem();
    final result = await BackupExporter(
      library: repo,
      progress: progress,
      settings: DriftSettingsStore(db),
      storage: _storage,
      sourceFileSystem: fs,
      now: () => DateTime.utc(2026, 12, 19, 10),
      appVersion: 'test',
      schemaVersion: schemaVersion,
      registry: sections ?? registry,
      deflater: createIoZipDeflater,
    ).export(BackupDestination(fileSystem: dest, path: '/out/b.zip'));
    expect(result, isA<BackupExported>());
    return dest.bytesOf('/out/b.zip');
  }

  Future<BackupImported> import(
    List<int> backup,
    BackupImportMode mode, {
    BackupSectionRegistry? registry,
  }) async {
    final source = MemoryImportFileSystem()..addFile(_path, backup);
    final result = await BackupImporter(
      database: db,
      storage: _storage,
      fileSystem: fs,
      documents: docs,
      linkedReader: FakeLinkedDocumentReader(access: docs),
      registry: registry ?? this.registry,
      features: features,
      progress: progress,
      inflater: createIoZipInflater,
      clock: () => DateTime.utc(2026, 12, 19),
    ).import(source, _path, mode: mode);
    expect(result, isA<BackupImported>(), reason: '$result');
    return result as BackupImported;
  }
}

/// A valid, distinct hex digest made from [id].
String _fakeSha(String id) =>
    ('${id.codeUnits.map((c) => c.toRadixString(16)).join()}${'0' * 64}')
        .substring(0, 64);
