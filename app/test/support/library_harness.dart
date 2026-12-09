import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo_core/golpo_core.dart';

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
    repository = DriftLibraryRepository(db);
    progress = DriftProgressStore(db, interval: const Duration(days: 1));
  }

  final LibraryDatabase db;
  late final DriftLibraryRepository repository;
  late final DriftProgressStore progress;

  /// Folders added by name, so steps can refer to them.
  final Map<String, LibraryFolder> folders = {};

  /// What was seeded for each book title: author, source and percent.
  final Map<String, ({String? author, String? source, int? percent})> seeded =
      {};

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
    seeded[title] = (author: author, source: sourceId, percent: percent);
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

TestLibrary? _current;

/// The in-memory library of the running test, created on first use.
TestLibrary get testLibrary {
  if (_current == null) {
    final library = _current = TestLibrary();
    addTearDown(() {
      _current = null;
      unawaited(library.db.close());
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
    database ?? libraryDatabaseProvider.overrideWith((ref) async => library.db),
    coverFileReaderProvider.overrideWith(
      (ref) => (absolutePath) async {
        final prefix = '$root/';
        return absolutePath.startsWith(prefix)
            ? library.coverFiles[absolutePath.substring(prefix.length)]
            : null;
      },
    ),
  ];
}
