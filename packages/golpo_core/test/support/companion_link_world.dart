/// A real temporary storage root, an in-memory library database, the ingest
/// pipeline with the fake converter and a [CompanionTextService], shared by
/// the link service test and the companion text steps (add-companion-texts
/// task 1.8).
library;

import 'dart:io';

import 'package:drift/drift.dart'
    show BooleanExpressionOperators, OrderingTerm, Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';

import '../bdd/runner.dart' show findRepoRoot;
import 'fake_text_converter.dart';

/// Wraps a worker to count its runs and to run code between the worker and
/// the commit.
final class CountingTextWorker implements TextIngestWorker {
  CountingTextWorker(this.inner);

  final TextIngestWorker inner;

  /// How many ingests reached the worker.
  var prepares = 0;

  /// Runs after the worker finished and before the pipeline commits.
  Future<void> Function()? afterPrepare;

  @override
  Future<TextPrepareResult> prepare(
    TextPrepareJob job, {
    required ImportCancelToken cancelToken,
    void Function(TextIngestProgress progress)? onProgress,
  }) async {
    prepares++;
    final result = await inner.prepare(
      job,
      cancelToken: cancelToken,
      onProgress: onProgress,
    );
    await afterPrepare?.call();
    return result;
  }
}

/// The fake converter, or [real] when a scenario wants the real ones.
final class SwitchableTextConverter implements TextConverter {
  SwitchableTextConverter(this.fake);

  final FakeTextConverter fake;

  /// The converter to use instead of [fake]; null for the fake.
  TextConverter? real;

  @override
  Future<TextConversionResult> convert(
    TextConversionRequest request, {
    required ImportFileSystem fileSystem,
    required bool Function() isCancelled,
    void Function(double fraction)? onProgress,
  }) => (real ?? fake).convert(
    request,
    fileSystem: fileSystem,
    isCancelled: isCancelled,
    onProgress: onProgress,
  );
}

/// The free bytes the scenario's device reports (null: not reported).
final class FreeSpaceProbe {
  int? bytes;

  Future<int?> read() async => bytes;
}

/// The derived rows of one book.
typedef BookDataCounts = ({int matches, int positions, int corrections});

/// See the library comment.
final class CompanionLinkWorld {
  CompanionLinkWorld._(
    this.tmp,
    this.root,
    this.db,
    this.converter,
    this.switchable,
    this.worker,
    this.service,
    this.hookCalls,
    this.hookRestored,
    this.freeSpace,
  );

  /// Creates the world; call [dispose] when done.
  static CompanionLinkWorld create({TextConverter? realConverter}) {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    // In a folder of its own: a file that escapes [tmp] is seen, and nothing
    // other programs leave in the shared temporary folder is mistaken for one.
    final tmp = Directory(
      '${Directory.systemTemp.createTempSync('golpo_link_service_').path}/world',
    )..createSync();
    final root = tmp.resolveSymbolicLinksSync();
    Directory('$root/storage').createSync();
    final db = LibraryDatabase(NativeDatabase.memory());
    final converter = FakeTextConverter();
    final switchable = SwitchableTextConverter(converter)..real = realConverter;
    const fs = IoImportFileSystem();
    final worker = CountingTextWorker(
      InProcessTextIngestWorker(
        fileSystem: fs,
        inflater: createIoZipInflater,
        converter: switchable,
      ),
    );
    final hookCalls = <(String, CompanionTextLink)>[];
    final hookRestored = <bool>[];
    final space = FreeSpaceProbe();
    final service = CompanionTextService(
      database: db,
      pipeline: TextIngestPipeline(
        fileSystem: fs,
        storageRoot: FixedStorageRoot('$root/storage'),
        worker: worker,
        freeSpaceBytes: space.read,
      ),
      fileSystem: fs,
      storageRoot: FixedStorageRoot('$root/storage'),
      onLinked: (bookId, text, restored) {
        hookCalls.add((bookId, text));
        hookRestored.add(restored);
      },
    );
    return CompanionLinkWorld._(
      tmp,
      root,
      db,
      converter,
      switchable,
      worker,
      service,
      hookCalls,
      hookRestored,
      space,
    );
  }

  /// Another service over the same database, storage and worker.
  CompanionTextService newService({
    ChapterMatchRecomputer? onLinked,
    DateTime Function()? clock,
  }) => CompanionTextService(
    database: db,
    pipeline: TextIngestPipeline(
      fileSystem: const IoImportFileSystem(),
      storageRoot: FixedStorageRoot(storage),
      worker: worker,
      freeSpaceBytes: freeSpace.read,
    ),
    fileSystem: const IoImportFileSystem(),
    storageRoot: FixedStorageRoot(storage),
    onLinked: onLinked,
    clock: clock,
  );

  /// A reader-side opener over the same database, storage and worker.
  CompanionTextOpener newOpener() => CompanionTextOpener(
    database: db,
    pipeline: TextIngestPipeline(
      fileSystem: const IoImportFileSystem(),
      storageRoot: FixedStorageRoot(storage),
      worker: worker,
      freeSpaceBytes: freeSpace.read,
    ),
    fileSystem: const IoImportFileSystem(),
  );

  final Directory tmp;
  final String root;
  final LibraryDatabase db;
  final FakeTextConverter converter;

  /// What the worker converts with: the fake, or the converter set in
  /// [SwitchableTextConverter.real] (the real registry).
  final SwitchableTextConverter switchable;
  final CountingTextWorker worker;
  final CompanionTextService service;

  /// Every call of the matching hook, in order.
  final List<(String, CompanionTextLink)> hookCalls;

  /// The `restored` flag of every hook call, in order.
  final List<bool> hookRestored;

  /// The free space the device reports to the ingest.
  final FreeSpaceProbe freeSpace;

  /// The storage root the service writes into.
  String get storage => '$root/storage';

  /// `<storage>/Texts`.
  String get textsDirectory => '$storage/${TextIngestLayout.textsDirectory}';

  /// `<storage>/.golpo-text-staging`.
  String get stagingDirectory =>
      '$storage/${TextIngestLayout.stagingDirectory}';

  /// Releases the database and the files.
  Future<void> dispose() async {
    await db.close();
    if (tmp.parent.existsSync()) tmp.parent.deleteSync(recursive: true);
  }

  /// A book row with progress at [positionSeconds] and [chapters] chapters.
  Future<String> addBook(
    String title, {
    String? author,
    String? coverPath,
    int chapters = 0,
    int positionSeconds = 0,
  }) async {
    final id = 'book-${title.toLowerCase().replaceAll(' ', '-')}';
    await db
        .into(db.items)
        .insert(
          ItemsCompanion.insert(
            id: id,
            kind: ItemKind.book,
            title: title,
            addedAt: DateTime.utc(2026, 1, 1),
            author: Value(author),
            coverPath: Value(coverPath),
          ),
        );
    await db
        .into(db.progress)
        .insert(
          ProgressCompanion.insert(
            bookId: id,
            positionMs: Value(positionSeconds * 1000),
          ),
        );
    for (var i = 0; i < chapters; i++) {
      await db
          .into(db.chapters)
          .insert(
            ChaptersCompanion.insert(
              id: '$id-ch$i',
              bookId: id,
              chapterIndex: i,
              title: 'Chapter ${i + 1}',
              startMs: i * 60000,
              endMs: (i + 1) * 60000,
            ),
          );
    }
    return id;
  }

  /// Everything about a book that linking must not change.
  Future<List<Object?>> audiobookFacts(String bookId) async {
    final item = await (db.select(
      db.items,
    )..where((t) => t.id.equals(bookId))).getSingle();
    final progress = await (db.select(
      db.progress,
    )..where((t) => t.bookId.equals(bookId))).getSingle();
    final chapters =
        await (db.select(db.chapters)
              ..where((t) => t.bookId.equals(bookId))
              ..orderBy([(t) => OrderingTerm.asc(t.chapterIndex)]))
            .get();
    return [item, progress, ...chapters];
  }

  /// The playback position of a book, in seconds.
  Future<int> positionSeconds(String bookId) async {
    final row = await (db.select(
      db.progress,
    )..where((t) => t.bookId.equals(bookId))).getSingle();
    return row.positionMs ~/ 1000;
  }

  /// Gives a book chapter matches, a reading position and a correction
  /// point.
  Future<void> seedBookData(String bookId) async {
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

  /// How many derived rows a book has.
  Future<BookDataCounts> bookData(String bookId) async => (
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

  /// How many `manual` match rows a book has.
  Future<int> manualMatches(String bookId) async =>
      (await (db.select(db.textChapterMatches)..where(
                (t) => t.bookId.equals(bookId) & t.origin.equals('manual'),
              ))
              .get())
          .length;

  /// A file "picked" on the device.
  Future<TextFileSource> pick(String name, List<int> bytes) async {
    final path = '${tmp.path}/picked/$name';
    File(path)
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes);
    return (await TextFileSource.stat(const IoImportFileSystem(), path))!;
  }

  /// The bytes of a fixture in `test/fixtures/companion/`.
  List<int> fixture(String name) => File(
    '${findRepoRoot().path}/packages/golpo_core/test/fixtures/companion/$name',
  ).readAsBytesSync();

  /// Files below [dir] as sorted relative paths.
  List<String> filesBelow(String dir) {
    final d = Directory(dir);
    if (!d.existsSync()) return const [];
    return [
      for (final e in d.listSync(recursive: true))
        if (e is File) e.path.substring(dir.length + 1),
    ]..sort();
  }

  /// Bytes of every file below `Texts/`.
  int storedTextBytes() {
    final d = Directory(textsDirectory);
    if (!d.existsSync()) return 0;
    return [
      for (final e in d.listSync(recursive: true))
        if (e is File) e.lengthSync(),
    ].fold(0, (a, b) => a + b);
  }

  /// Ids of the directories below `Texts/`.
  List<String> textDirectories() {
    final d = Directory(textsDirectory);
    if (!d.existsSync()) return const [];
    return [
      for (final e in d.listSync())
        if (e is Directory) e.path.split('/').last,
    ]..sort();
  }

  /// Staging is empty.
  bool get stagingEmpty =>
      filesBelow(stagingDirectory).isEmpty &&
      (!Directory(stagingDirectory).existsSync() ||
          Directory(stagingDirectory).listSync().isEmpty);

  /// Every companion text row, as links.
  Future<List<CompanionTextRow>> allTextRows() =>
      db.select(db.companionTexts).get();
}
