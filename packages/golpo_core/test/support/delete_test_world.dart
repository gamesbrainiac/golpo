/// A library, an in-memory file system and a fake player wired to a
/// [LibraryDeleter], shared by the deletion tests and BDD steps.
library;

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/testing.dart';

import '../library/sample_feature.dart';
import 'import_test_file_systems.dart';

/// Wraps a [MemoryImportFileSystem] to log deletes, fail chosen ones and
/// pretend chosen directories are symbolic links.
final class DeleteTestFileSystem implements ImportFileSystem {
  DeleteTestFileSystem(this.inner);

  final MemoryImportFileSystem inner;

  /// Paths passed to [delete], in order.
  final List<String> deleted = [];

  /// A delete of a path containing one of these fails with a permission error.
  final Set<String> failDeleteContaining = {};

  /// Called at the start of every delete (for ordering assertions).
  void Function(String path)? onDelete;

  /// `resolveLinks` answers from this map (path to real path).
  final Map<String, String> links = {};

  @override
  Future<void> delete(String path) async {
    onDelete?.call(path);
    deleted.add(path);
    for (final needle in failDeleteContaining) {
      if (path.contains(needle)) {
        throw ImportIoException(
          ImportIoErrorKind.permissionDenied,
          'Cannot delete $path',
        );
      }
    }
    await inner.delete(path);
  }

  @override
  Future<String> resolveLinks(String path) async => links[path] ?? path;

  @override
  Future<ImportEntryInfo?> stat(String path) => inner.stat(path);

  @override
  Future<ChunkReader> openRead(String path) => inner.openRead(path);

  @override
  Future<ChunkWriter> createWrite(String path) => inner.createWrite(path);

  @override
  Future<void> createDirectory(String path, {bool recursive = false}) =>
      inner.createDirectory(path, recursive: recursive);

  @override
  Future<void> rename(String from, String to) => inner.rename(from, to);

  @override
  Future<List<String>> list(String path) => inner.list(path);
}

/// A [BookLauncher] that writes `unload <id>` into [events], the same list
/// [DeleteWorld] fills with `delete <path>`, so tests can assert the order.
final class RecordingBookLauncher implements BookLauncher {
  RecordingBookLauncher(this.events);

  /// Ordered log shared with the file system.
  final List<String> events;

  /// Ids passed to [unload], in order.
  final List<String> unloaded = [];

  @override
  Future<void> unload(String bookId) async {
    unloaded.add(bookId);
    events.add('unload $bookId');
  }

  @override
  Future<BookLaunchResult> open(String bookId) async => BookLaunchResult.opened;

  @override
  Future<BookLaunchResult> resume(String bookId) async =>
      BookLaunchResult.opened;
}

final class _FailableDocumentAccess extends FakeDocumentAccess {
  bool fail = false;

  @override
  Future<void> releaseGrant(String uri) async {
    if (fail) throw DocumentException(DocumentErrorKind.notFound, uri);
    await super.releaseGrant(uri);
  }
}

/// The storage root every delete test uses.
const deleteTestRoot = '/data';

/// The whole setup of a deletion test.
final class DeleteWorld {
  DeleteWorld._(
    this.db,
    this.repo,
    this.mem,
    this.fs,
    this.launcher,
    this.events,
  ) {
    deleter = LibraryDeleter(
      documentAccess: documents,
      repository: repo,
      resolver: const StorageResolver(FixedStorageRoot(deleteTestRoot)),
      fileSystem: fs,
      launcher: launcher,
    );
  }

  /// Creates the world with the sample feature tables and delete hook.
  static Future<DeleteWorld> create() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final db = LibraryDatabase(NativeDatabase.memory());
    await db.customStatement(
      'CREATE TABLE sample_notes (id INTEGER NOT NULL PRIMARY KEY '
      'AUTOINCREMENT, book_id TEXT NOT NULL REFERENCES items (id) '
      'ON DELETE CASCADE, text TEXT NOT NULL)',
    );
    await db.customStatement(
      'CREATE TABLE sample_tags (book_id TEXT NOT NULL, tag TEXT NOT NULL)',
    );
    final features = LibraryFeatureRegistry()..register(sampleFeature());
    final mem = MemoryImportFileSystem();
    final fs = DeleteTestFileSystem(mem);
    final events = <String>[];
    fs.onDelete = (path) => events.add('delete $path');
    return DeleteWorld._(
      db,
      DriftLibraryRepository(db, features: features),
      mem,
      fs,
      RecordingBookLauncher(events),
      events,
    );
  }

  /// The document provider; linked books hold a grant here.
  final FakeDocumentAccess documents = _FailableDocumentAccess();

  /// Makes every grant release fail while true.
  set failRelease(bool value) =>
      (documents as _FailableDocumentAccess).fail = value;

  final LibraryDatabase db;
  final DriftLibraryRepository repo;
  final MemoryImportFileSystem mem;
  final DeleteTestFileSystem fs;
  final RecordingBookLauncher launcher;

  /// `unload <id>` and `delete <path>` entries in the order they happened.
  final List<String> events;
  late final LibraryDeleter deleter;

  /// Creates a book with audio files and a cover on the file system, a
  /// progress row, a note (the bookmark) and a tag.
  Future<LibraryBook> addBook(
    String title, {
    String? parentId,
    String? id,
    bool withCover = true,
    List<String> fileNames = const ['part1.mp3'],
  }) async {
    final book = await repo.createBook(
      NewBook(
        id: id,
        title: title,
        parentId: parentId,
        files: [for (final n in fileNames) NewBookFile(relativePath: n)],
      ),
    );
    for (final n in fileNames) {
      mem.addFile('$deleteTestRoot/Books/${book.id}/$n', [1, 2, 3]);
    }
    if (withCover) {
      mem.addFile('$deleteTestRoot/Covers/${book.id}.jpg', [9]);
    }
    await db.customInsert(
      'INSERT OR REPLACE INTO progress (book_id, position_ms) VALUES (?, 5000)',
      variables: [Variable.withString(book.id)],
    );
    final notes = SampleNotes(db);
    await notes.add(book.id, 'bookmark');
    await notes.tag(book.id, 'tag');
    return book;
  }

  /// Creates a book linked to the document [documentName] (its URI is the
  /// name, and a grant of its own covers it), with progress and a bookmark.
  /// Nothing is written under the storage root, as for a real linked import.
  Future<LibraryBook> addLinkedBook(
    String title,
    String documentName, {
    String? parentId,
    String? relativePath,
  }) async {
    documents.addDocument(documentName, displayName: documentName);
    documents.seedGrant(documentName);
    final book = await repo.createBook(
      NewBook(
        title: title,
        parentId: parentId,
        files: [
          NewBookFile(
            relativePath: relativePath ?? documentName.split('/').last,
            link: LinkedLocation(
              documentUri: documentName,
              grantUri: documentName,
              displayName: documentName,
              modifiedAt: DateTime.utc(2026),
            ),
          ),
        ],
      ),
    );
    await db.customInsert(
      'INSERT OR REPLACE INTO progress (book_id, position_ms) VALUES (?, 5000)',
      variables: [Variable.withString(book.id)],
    );
    await SampleNotes(db).add(book.id, 'bookmark');
    return book;
  }

  /// Number of rows in [table].
  Future<int> count(String table) => SampleNotes(db).count(table);

  /// Whether the file at [path] under the storage root exists.
  bool fileExists(String path) => mem.lengthOf('$deleteTestRoot/$path') != null;

  /// Whether any file lives under [path] under the storage root.
  bool hasFilesUnder(String path) =>
      mem.filesUnder('$deleteTestRoot/$path').isNotEmpty;

  Future<void> close() => db.close();
}
