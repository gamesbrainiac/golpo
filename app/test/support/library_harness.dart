import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/delete_book.dart';
import 'package:golpo/features/library/library_availability_providers.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/testing.dart';

import 'listening_harness.dart';
import 'player_harness.dart';
import 'test_file_system.dart';

String? _storageDir;

/// The storage root every test library uses: a real temp directory (so
/// imports can copy files into it), removed when the test ends.
String get testStorageRoot {
  if (_storageDir == null) {
    final dir = Directory.systemTemp.createTempSync('golpo-test-storage-');
    _storageDir = dir.path;
    addTearDown(() {
      _storageDir = null;
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
  }
  return _storageDir!;
}

/// An in-memory library for one test: the database the app reads, helpers to
/// seed it, and the cover files the app can "read".
///
/// Tests (and BDD steps) get the current one from [testLibrary], seed it
/// before or after the app is pumped (the Library tab updates live), and
/// [libraryOverrides] puts it under the app. It is closed when the test ends.
class TestLibrary {
  TestLibrary() : db = LibraryDatabase(NativeDatabase.memory()) {
    features = LibraryFeatureRegistry()
      ..register(playbackLibraryFeature(database: () => db));
    repository = DriftLibraryRepository(db, features: features);
    progress = DriftProgressStore(
      db,
      interval: const Duration(days: 1),
      clock: () => DateTime.now().add(_skew),
    );
  }

  final LibraryDatabase db;

  /// The features registered like the app does (the playback settings).
  late final LibraryFeatureRegistry features;

  /// Creates the registered features' tables on the in-memory database (the
  /// app's migration runner does this for a database file). Awaited by the
  /// database override of [libraryOverrides].
  late final Future<void> ready = _createFeatureTables();

  Future<void> _createFeatureTables() async {
    final context = _DriftMigrationContext(db);
    for (final feature in features.features) {
      for (final step in feature.steps) {
        await step.apply(context);
      }
    }
  }

  /// Added to the progress store's clock; [markPlayed] grows it so each play
  /// is later than the one before, however fast the test runs.
  Duration _skew = Duration.zero;

  /// Records that the book titled [title] was played now, later than every
  /// play recorded before.
  Future<void> markPlayed(String title) async {
    _skew += const Duration(minutes: 1);
    await progress.recordPlayed(bookIds[title]!);
  }

  late final DriftLibraryRepository repository;
  late final DriftProgressStore progress;

  /// Folders added by name, so steps can refer to them.
  final Map<String, LibraryFolder> folders = {};

  /// What was seeded for each book title: author, source and percent.
  final Map<String, ({String? author, String? source, int? percent})> seeded =
      {};

  /// The id of each book added by title.
  final Map<String, String> bookIds = {};

  /// Cover files by their path relative to the storage root.
  final Map<String, Uint8List> coverFiles = {};

  /// Adds a book with one file of [durationMs] and, when [percent] is given,
  /// a saved position of that share of it.
  Future<LibraryBook> addBook(
    String title, {
    String? author,
    String? sourceId,
    String? parentId,
    String? coverPath,
    int durationMs = 3600000,
    int? percent,
    bool finished = false,
  }) async {
    final book = await repository.createBook(
      NewBook(
        title: title,
        author: author,
        sourceId: sourceId,
        parentId: parentId,
        coverPath: coverPath,
        files: [NewBookFile(relativePath: 'a.mp3', durationMs: durationMs)],
      ),
    );
    if (percent != null && percent > 0) {
      await progress.setPosition(book.id, durationMs * percent ~/ 100);
      await progress.flush();
    }
    if (finished) await progress.markFinished(book.id);
    bookIds[title] = book.id;
    seeded[title] = (author: author, source: sourceId, percent: percent);
    return book;
  }

  /// Adds a linked book: its one file is a document the user keeps, covered
  /// by a grant of its own, with nothing under Golpo's storage.
  Future<LibraryBook> addLinkedBook(String title) async {
    final book = await repository.createBook(
      NewBook(
        title: title,
        files: [
          NewBookFile(
            relativePath: 'a.m4b',
            durationMs: 3600000,
            link: LinkedLocation(
              documentUri: 'content://docs/$title/a.m4b',
              grantUri: 'content://docs/$title/a.m4b',
              displayName: 'a.m4b',
              modifiedAt: DateTime.utc(2026),
            ),
          ),
        ],
      ),
    );
    bookIds[title] = book.id;
    seeded[title] = (author: null, source: null, percent: null);
    return book;
  }

  /// Adds [count] books titled `prefix 1` to `prefix count`.
  Future<void> addBooks(
    int count, {
    String? parentId,
    String prefix = 'Book',
  }) async {
    for (var i = 1; i <= count; i++) {
      await repository.createBook(
        NewBook(title: '$prefix $i', parentId: parentId),
      );
    }
  }

  Future<LibraryFolder> addFolder(String title, {String? parentId}) async {
    final folder = await repository.createFolder(
      title: title,
      parentId: parentId,
    );
    folders[title] = folder;
    return folder;
  }
}

/// Runs feature migration steps on a drift database.
final class _DriftMigrationContext implements MigrationContext {
  _DriftMigrationContext(this.db);

  final LibraryDatabase db;

  @override
  Future<void> execute(String sql, [List<Object?> parameters = const []]) =>
      db.customStatement(sql, parameters);

  @override
  Future<List<Map<String, Object?>>> select(
    String sql, [
    List<Object?> parameters = const [],
  ]) async {
    final rows = await db
        .customSelect(
          sql,
          variables: [for (final p in parameters) Variable<Object>(p)],
        )
        .get();
    return [for (final r in rows) r.data];
  }
}

FakeBookLauncher? _launcher;

/// The fake launcher of the running test: the player the Library tab opens
/// books on, once a test puts it under the app with `bookLauncherProvider`.
FakeBookLauncher get testLauncher {
  if (_launcher == null) {
    _launcher = FakeBookLauncher();
    addTearDown(() => _launcher = null);
  }
  return _launcher!;
}

TestLibrary? _current;

/// The in-memory library of the running test, created on first use.
TestLibrary get testLibrary {
  if (_current == null) {
    final library = _current = TestLibrary();
    addTearDown(() {
      _current = null;
      // One turn later: drift forgets streams the app has just left in a
      // timer, and its close() fails when that happens while it runs.
      unawaited(Future(library.db.close));
    });
  }
  return _current!;
}

/// The provider overrides that put [testLibrary] under the app. [database]
/// replaces the override of the database provider (to delay or fail the open);
/// [storagePath] replaces the fixed fake storage root, for tests that import
/// real files into a temp directory.
List<Override> libraryOverrides({Override? database, String? storagePath}) {
  final library = testLibrary;
  final root = storagePath ?? testStorageRoot;
  return [
    storageRootProvider.overrideWith((ref) async => FixedStorageRoot(root)),
    database ??
        libraryDatabaseProvider.overrideWith((ref) async {
          await library.ready;
          return library.db;
        }),
    coverFileReaderProvider.overrideWith(
      (ref) => (absolutePath) async {
        final prefix = '$root/';
        return absolutePath.startsWith(prefix)
            ? library.coverFiles[absolutePath.substring(prefix.length)]
            : null;
      },
    ),
    libraryFileSystemProvider.overrideWithValue(testFileSystem),
    scanExistenceCheckerProvider.overrideWithValue(_testChecker()),
    bookExistenceCheckerProvider.overrideWithValue(_testChecker()),
    ...playerOverrides(),
    ...listeningOverrides(),
  ];
}

/// An existence checker with no disk behind it: a file exists unless its
/// name is in [TestPlayer.missingFiles] (like `playbackFileExistsProvider`).
FileExistenceChecker _testChecker() {
  final player = testPlayer;
  return _SetExistenceChecker(player.missingFiles);
}

final class _SetExistenceChecker implements FileExistenceChecker {
  _SetExistenceChecker(this._missingNames);

  final Set<String> _missingNames;

  @override
  Future<ExistenceReport?> check(
    List<String> paths, {
    ImportCancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) return null;
    return ExistenceReport(
      missing: {
        for (final path in paths)
          if (_missingNames.any(path.endsWith)) path,
      },
      workerName: null,
    );
  }
}
