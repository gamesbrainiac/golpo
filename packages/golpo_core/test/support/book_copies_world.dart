/// Books that hold the same audiobook twice, and a library, file system and
/// player to keep one copy in (add-search-and-downloads task 4.10).
library;

import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/testing.dart';
import 'package:golpo_core/library_db_io.dart';
import 'package:golpo_core/playback/testing.dart';

import 'import_test_file_systems.dart';

/// What was measured on a device on 2026-12-28.
abstract final class SeenCopies {
  static const firstMs = 84384031;
  static const firstBytes = 1340420800;
  static const secondMs = 84377504;
  static const secondBytes = 1309227657;
  static const chapters = 113;

  /// Chapter lengths of the first copy: between 4 and about 21 minutes.
  static List<int> firstLengths() => _summing(firstMs);

  /// The same chapters a little longer or shorter, up to about a second.
  static List<int> secondLengths() {
    final first = firstLengths();
    final out = [
      for (var i = 0; i < chapters; i++) first[i] + (i.isEven ? -700 : 600),
    ];
    // What is left of the measured difference goes into all chapters alike.
    final step = secondMs > out.fold(0, (a, b) => a + b) ? 1 : -1;
    for (
      var i = 0;
      out.fold(0, (a, b) => a + b) != secondMs;
      i = (i + 1) % chapters
    ) {
      out[i] += step;
    }
    return out;
  }

  static List<int> _summing(int total) {
    final weights = [for (var i = 0; i < chapters; i++) 4 + (i * 37) % 18];
    final sum = weights.fold(0, (a, b) => a + b);
    final out = [for (final w in weights) total * w ~/ sum];
    out[0] += total - out.fold(0, (a, b) => a + b);
    return out;
  }
}

/// One file of a made-up book: its chapter lengths and titles.
final class CopyFile {
  CopyFile(
    this.name,
    this.lengths, {
    List<String>? titles,
    this.sizeBytes = 3,
    this.link,
    this.silenceMs = 0,
  }) : titles =
           titles ??
           [for (var i = 0; i < lengths.length; i++) 'Chapter ${i + 1}'];

  final String name;
  final List<int> lengths;
  final List<String> titles;
  final int sizeBytes;
  final LinkedLocation? link;

  /// Sound after the last chapter.
  final int silenceMs;

  int get durationMs => lengths.fold(silenceMs, (a, b) => a + b);
}

/// The files and chapters of [files] as an import stores them.
(List<NewBookFile>, List<NewBookChapter>) partsOf(List<CopyFile> files) {
  final chapters = <NewBookChapter>[];
  var offset = 0;
  for (final f in files) {
    var at = offset;
    for (var i = 0; i < f.lengths.length; i++) {
      chapters.add(
        NewBookChapter(
          title: f.titles[i],
          startMs: at,
          endMs: at + f.lengths[i],
        ),
      );
      at += f.lengths[i];
    }
    offset += f.durationMs;
  }
  return (
    [
      for (final f in files)
        NewBookFile(
          relativePath: f.name,
          durationMs: f.durationMs,
          sizeBytes: f.sizeBytes,
          link: f.link,
        ),
    ],
    chapters,
  );
}

/// [files] as a stored book, without a library.
BookDetails detailsOf(List<CopyFile> files) {
  final (parts, chapters) = partsOf(files);
  return BookDetails(
    book: LibraryBook(
      id: 'b',
      parentId: null,
      sortOrder: 0,
      title: 'Book',
      addedAt: DateTime.utc(2026),
    ),
    files: [
      for (var i = 0; i < parts.length; i++)
        BookFile(
          id: 'f$i',
          index: i,
          relativePath: parts[i].relativePath,
          durationMs: parts[i].durationMs,
          sizeBytes: parts[i].sizeBytes,
          link: parts[i].link,
        ),
    ],
    chapters: [
      for (var i = 0; i < chapters.length; i++)
        BookChapter(
          id: 'c$i',
          index: i,
          title: chapters[i].title,
          startMs: chapters[i].startMs,
          endMs: chapters[i].endMs,
        ),
    ],
  );
}

/// The two files seen on the device.
List<CopyFile> seenFiles() => [
  CopyFile(
    'a.m4b',
    SeenCopies.firstLengths(),
    sizeBytes: SeenCopies.firstBytes,
  ),
  CopyFile(
    'b.m4b',
    SeenCopies.secondLengths(),
    sizeBytes: SeenCopies.secondBytes,
  ),
];

/// Lengths of a short book, all clearly different: 2:00, 2:37, 3:14 ...
List<int> shortLengths([int count = 8]) => [
  for (var i = 0; i < count; i++) 120000 + i * 37000,
];

/// A library with a player over it.
final class CopiesWorld {
  CopiesWorld._(this._dir) {
    db = openLibraryDatabase(
      '${_dir.path}/library.sqlite',
      features: features,
      executor: NativeDatabase.new,
    );
    repo = DriftLibraryRepository(db, features: features);
    progress = DriftProgressStore(db, interval: const Duration(days: 1));
    bookmarks = DriftBookmarkStore(db);
    // The player's own lengths win over the stored ones, so it must know them.
    final short = shortLengths().fold(0, (a, b) => a + b);
    backend = FakeAudioBackend(
      clock,
      durations: {
        for (final id in _ids) ...{
          pathOf(id, 'a.m4b'): Duration(milliseconds: short),
          pathOf(id, 'b.m4b'): Duration(milliseconds: short + 8 * 300),
        },
      },
    );
    final source = LibraryBookSource(
      repo,
      resolver,
      fileExists: (path) async => mem.lengthOf(path) != null,
      documents: documents,
    );
    engine = PlaybackEngine(
      backend: backend,
      store: ProgressPlaybackStore(progress),
      source: source,
      clock: clock,
    );
    launcher = PlaybackBookLauncher(engine: engine, source: source);
  }

  static Future<CopiesWorld> create() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    return CopiesWorld._(Directory.systemTemp.createTempSync('golpo_copies_'));
  }

  static const root = '/data';
  static const resolver = StorageResolver(FixedStorageRoot(root));

  final Directory _dir;
  final features = LibraryFeatureRegistry()..register(playbackLibraryFeature());
  final mem = MemoryImportFileSystem();
  final documents = FakeDocumentAccess();
  final clock = FakeClock();
  late final LibraryDatabase db;
  late final DriftLibraryRepository repo;
  late final DriftProgressStore progress;
  late final DriftBookmarkStore bookmarks;
  late final FakeAudioBackend backend;
  late final PlaybackEngine engine;
  late final PlaybackBookLauncher launcher;

  static const _ids = ['book-1', 'book-2', 'book-3'];
  int _added = 0;

  /// The id of the book added last.
  late String bookId;

  /// Free slot for the steps.
  Object? memo;

  /// A keeper; [failAt] names the step at which the app "dies".
  BookCopyKeeper keeper({String? failAt, ImportFileSystem? fileSystem}) =>
      BookCopyKeeper(
        database: db,
        repository: repo,
        resolver: resolver,
        fileSystem: fileSystem ?? mem,
        features: features,
        documents: documents,
        release: releaseFromEngine(engine, launcher: launcher),
        hook: failAt == null
            ? null
            : (step) {
                if (step == failAt) throw StateError('killed at $step');
              },
      );

  /// Stores a book of [files] with its files on the "disk".
  Future<LibraryBook> add(List<CopyFile> files, {String title = 'Book'}) async {
    final (parts, chapters) = partsOf(files);
    final book = await repo.createBook(
      NewBook(
        id: _ids[_added++],
        title: title,
        files: parts,
        chapters: chapters,
        contentHash: 'v1m:both',
      ),
    );
    for (final f in files) {
      if (f.link != null) continue;
      mem.addGeneratedFile(pathOf(book.id, f.name), f.sizeBytes);
    }
    bookId = book.id;
    return book;
  }

  /// Two equal copies of a short book; the second is 0.3 s longer per
  /// chapter.
  Future<LibraryBook> addTwice({int count = 8}) => add([
    CopyFile('a.m4b', shortLengths(count), sizeBytes: 300),
    CopyFile('b.m4b', [
      for (final l in shortLengths(count)) l + 300,
    ], sizeBytes: 301),
  ]);

  /// The same as two files of the listener's own.
  Future<LibraryBook> addTwiceLinked() async {
    LinkedLocation at(String name) {
      final uri = 'content://docs/$name';
      documents.addDocument(uri, displayName: name);
      documents.seedGrant(uri);
      return LinkedLocation(
        documentUri: uri,
        grantUri: uri,
        displayName: name,
        modifiedAt: DateTime.utc(2026),
      );
    }

    return add([
      CopyFile('a.m4b', shortLengths(), link: at('a.m4b')),
      CopyFile('b.m4b', shortLengths(), link: at('b.m4b')),
    ]);
  }

  static String pathOf(String bookId, String name) =>
      '$root/Books/$bookId/$name';

  bool exists(String name) => mem.lengthOf(pathOf(bookId, name)) != null;

  Future<BookDetails> details() async => (await repo.getBook(bookId))!;

  Future<BookCopies> copies() async => findBookCopies(await details())!;

  Future<KeepCopyResult> keep(int copy, {BookCopyKeeper? by}) async =>
      (by ?? keeper()).keepOnly(bookId, await copies(), kept: copy);

  /// Links a text of [chapters] chapters to the book.
  Future<void> linkText() => db
      .into(db.companionTexts)
      .insert(
        CompanionTextsCompanion.insert(
          id: 'text',
          format: 'epub',
          title: 'Text',
          sourceKind: 'device',
          size: 1,
          sha256: 'x',
          convertedVersion: 1,
          importedAt: DateTime.utc(2026),
        ).copyWith(bookId: Value(bookId)),
      );

  /// The book's own download of its two files, in [state].
  Future<void> addDownload(DownloadEntryState state) async {
    await db
        .into(db.downloads)
        .insert(
          DownloadsCompanion.insert(
            id: 'entry',
            kind: DownloadKind.audiobook,
            bookId: bookId,
            pluginId: 'p',
            itemId: 'i',
            title: 'Book',
            state: state,
            queueOrder: 0,
            enqueuedAt: 0,
            updatedAt: 0,
            finishedAt: const Value(1),
          ),
        );
    for (final (i, size) in [300, 301].indexed) {
      await db
          .into(db.downloadFiles)
          .insert(
            DownloadFilesCompanion.insert(
              entryId: 'entry',
              ordinal: i,
              state: DownloadFileState.complete,
              sizeBytes: size,
              mimeType: 'audio/mp4',
              updatedAt: 0,
            ),
          );
    }
  }

  /// Everything the database holds about the book, to compare.
  Future<String> dump() async {
    final out = StringBuffer();
    for (final table in const [
      'items',
      'book_parts',
      'chapters',
      'progress',
      'settings',
      'text_chapter_matches',
      'text_correction_points',
      'text_heard_points',
      'playback_bookmarks',
      'download_files',
    ]) {
      final rows = await db
          .customSelect('SELECT * FROM $table ORDER BY rowid')
          .get();
      for (final r in rows) {
        out.writeln('$table ${r.data}');
      }
    }
    return '$out';
  }

  Future<void> close() async {
    await engine.dispose();
    await db.close();
    _dir.deleteSync(recursive: true);
  }
}
