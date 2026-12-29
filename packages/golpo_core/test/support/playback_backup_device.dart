/// Two-device backup fixtures for the playback backup sections: a file-backed
/// library with the playback feature and its backup sections, shared by the
/// section tests and the BDD steps.
library;

import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/testing.dart';
import 'package:golpo_core/library_backup_io.dart';
import 'package:golpo_core/library_db_io.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import 'backup_test_support.dart';
import 'import_test_file_systems.dart';

const _root = '/data/golpo-root';
const _path = '/in/golpo.backup.zip';
const _storage = StorageResolver(FixedStorageRoot(_root));

/// One device: a file-backed library with the playback feature.
final class PlaybackBackupDevice {
  PlaybackBackupDevice()
    : _dir = Directory.systemTemp.createTempSync('golpo_bkp_') {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    features = LibraryFeatureRegistry()
      ..register(playbackLibraryFeature(database: () => db));
    db = openLibraryDatabase(
      '${_dir.path}/library.sqlite',
      features: features,
      executor: NativeDatabase.new,
    );
    repo = DriftLibraryRepository(db, features: features);
    progress = DriftProgressStore(db);
    store = DriftBookmarkStore(db);
    settings = DriftPlaybackSettingsStore(db);
  }

  final Directory _dir;
  late final LibraryFeatureRegistry features;
  late final LibraryDatabase db;
  late final DriftLibraryRepository repo;
  late final DriftProgressStore progress;
  late final DriftBookmarkStore store;
  late final DriftPlaybackSettingsStore settings;

  /// The library's key/value settings, as the backup reads them.
  SettingsStore get settingsStore => DriftSettingsStore(db);
  final MemoryImportFileSystem fs = MemoryImportFileSystem();
  final FakeDocumentAccess docs = FakeDocumentAccess();

  Future<void> close() async {
    await progress.close();
    await db.close();
    _dir.deleteSync(recursive: true);
  }

  /// Puts the audio file of book [id] on this device.
  void addAudio(String id) => fs.addFile('$_root/Books/$id/$id.mp3', [1, 2, 3]);

  Future<void> book(String id, {bool onDisk = true}) async {
    if (onDisk) addAudio(id);
    await repo.createBook(
      NewBook(
        id: id,
        title: id,
        contentHash: 'hash-$id',
        files: [
          NewBookFile(relativePath: '$id.mp3', sizeBytes: 3, durationMs: 60000),
        ],
      ),
    );
  }

  Future<Bookmark> mark(
    String bookId,
    int positionMs, {
    BookmarkKind kind = BookmarkKind.manual,
    String? note,
    int created = 1000,
  }) => store.insert(
    bookId: bookId,
    positionMs: positionMs,
    createdAt: DateTime.fromMillisecondsSinceEpoch(created, isUtc: true),
    kind: kind,
    note: note,
  );

  BackupSectionRegistry get registry {
    final r = BackupSectionRegistry();
    features.registerBackupSections(r);
    return r;
  }

  /// A registry whose sections write the given documents instead (for
  /// backups holding odd content).
  static BackupSectionRegistry crafted(Map<String, Object?> documents) {
    final r = BackupSectionRegistry();
    for (final MapEntry(:key, :value) in documents.entries) {
      r.register(
        FunctionBackupSection(
          id: key,
          version: 1,
          export: (_) async => BackupSectionExport(value),
        ),
      );
    }
    return r;
  }

  Future<List<int>> export({BackupSectionRegistry? sections}) async {
    final dest = CaptureFileSystem();
    final result = await BackupExporter(
      library: repo,
      progress: progress,
      settings: DriftSettingsStore(db),
      storage: _storage,
      sourceFileSystem: fs,
      now: () => DateTime.utc(2026, 12, 19, 10),
      appVersion: 'test',
      schemaVersion: LibraryDatabase.currentSchemaVersion,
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
    final result = await tryImport(backup, mode, registry: registry);
    expect(result, isA<BackupImported>(), reason: '$result');
    return result as BackupImported;
  }

  /// Imports [backup] and returns the result, whether it was restored or refused.
  Future<BackupImportResult> tryImport(
    List<int> backup,
    BackupImportMode mode, {
    BackupSectionRegistry? registry,
  }) {
    final source = MemoryImportFileSystem()..addFile(_path, backup);
    return BackupImporter(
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
  }

  /// `position/kind/note` of the book's bookmarks.
  Future<List<String>> marks(String bookId) async => [
    for (final b in await store.list(bookId))
      '${b.positionMs}/${b.kind.name}/${b.note ?? '-'}',
  ];
}
