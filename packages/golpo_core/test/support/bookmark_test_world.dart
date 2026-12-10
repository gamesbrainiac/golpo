/// A file-backed library with the `playback` feature, a bookmark service and
/// a real [LibraryDeleter], shared by the bookmark tests and BDD steps.
library;

import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/testing.dart';
import 'package:golpo_core/library_db_io.dart';
import 'package:golpo_core/playback/testing.dart';

import 'import_test_file_systems.dart';

/// The library database opened through the migration runner, so the feature
/// steps run exactly as on a device.
final class BookmarkWorld {
  BookmarkWorld._(this._dir, this.clock) {
    _open();
  }

  /// Creates a world in a new temp directory (removed by [close]).
  static BookmarkWorld create() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    return BookmarkWorld._(
      Directory.systemTemp.createTempSync('golpo_bookmarks_'),
      FakeClock(DateTime.utc(2026, 12, 10, 8)),
    );
  }

  final Directory _dir;

  /// The clock the service stamps bookmarks with.
  final FakeClock clock;

  late LibraryFeatureRegistry features;
  late LibraryDatabase db;
  late DriftLibraryRepository repo;
  late DriftBookmarkStore store;
  late BookmarkService service;

  /// The in-memory file system the deleter works on.
  final MemoryImportFileSystem files = MemoryImportFileSystem();

  /// A deleter over [repo] (what the app uses to delete a book).
  LibraryDeleter get deleter => LibraryDeleter(
    repository: repo,
    resolver: const StorageResolver(FixedStorageRoot('/data')),
    fileSystem: files,
    launcher: FakeBookLauncher(),
  );

  String get path => '${_dir.path}/library.sqlite';

  void _open() {
    features = LibraryFeatureRegistry()..register(playbackLibraryFeature());
    db = openLibraryDatabase(
      path,
      features: features,
      executor: NativeDatabase.new,
    );
    repo = DriftLibraryRepository(db, features: features);
    store = DriftBookmarkStore(db);
    service = BookmarkService(store, clock: clock);
  }

  /// Closes and opens the same file again, as a restarted process.
  Future<void> reopen() async {
    await db.close();
    _open();
  }

  /// Creates a book of [duration] with six equal chapters (15 minutes by default); returns its id.
  Future<String> addBook(
    String title, {
    Duration duration = const Duration(minutes: 90),
  }) async {
    final part = duration.inMilliseconds ~/ 6;
    final book = await repo.createBook(
      NewBook(
        title: title,
        files: [
          NewBookFile(
            relativePath: '$title.mp3',
            durationMs: duration.inMilliseconds,
          ),
        ],
        chapters: [
          for (var i = 0; i < 6; i++)
            NewBookChapter(
              title: 'Chapter ${i + 1}',
              startMs: i * part,
              endMs: (i + 1) * part,
            ),
        ],
      ),
    );
    return book.id;
  }

  /// Number of rows in `playback_bookmarks`, whatever the book.
  Future<int> rowCount() async =>
      (await db
              .customSelect('SELECT COUNT(*) AS n FROM $bookmarksTable')
              .getSingle())
          .read<int>('n');

  Future<void> close() async {
    await db.close();
    if (_dir.existsSync()) _dir.deleteSync(recursive: true);
  }
}
