/// Keeps one copy of an audiobook that a book holds more than once, and
/// remembers the listener's answer (add-search-and-downloads task 4.10,
/// design D18). Nothing here runs without the listener's choice, except the
/// sweep of files a committed choice left behind.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' show max, min;

import 'package:drift/drift.dart';

import '../../src/companion/link/preserved_book_data.dart';
import '../../src/companion/matching/merge_copies.dart';
import '../../src/summaries/played_audio.dart';
import '../db/library_database.dart';
import '../db/library_feature.dart';
import '../db/played_rows.dart';
import '../db/tables.dart';
import '../drift_library_repository.dart' show WriteStepHook;
import '../import/content_hash.dart';
import '../import/import_file_system.dart';
import '../import/import_pipeline.dart' show ImportLayout;
import '../library_repository.dart';
import '../linked/document_access.dart';
import '../linked/grant_releaser.dart';
import '../linked/linked_document_reader.dart';
import '../models.dart';
import '../relative_path.dart';
import '../storage_root.dart';
import 'book_copies.dart';

/// Makes the player let go of a book, with its place saved. The returned
/// function gives the book back to the player: opened again at its stored
/// place, playing when it played before. Neither may throw for a book that
/// is not loaded.
typedef ReleaseBook = Future<Future<void> Function()> Function(String bookId);

/// Why nothing was changed.
enum KeepCopyRefusal {
  /// The book is gone.
  notFound,

  /// The files are not the ones the listener was asked about.
  changed,

  /// The book's own download has not finished.
  downloading,

  /// A file of the copy to keep is not on the device.
  keptFileMissing,

  /// The player did not let the book go, or the library could not be
  /// written.
  failed,
}

/// How [BookCopyKeeper.keepOnly] ended.
sealed class KeepCopyResult {
  const KeepCopyResult();
}

/// Only the chosen copy is left.
final class KeepCopyDone extends KeepCopyResult {
  const KeepCopyDone({required this.freedBytes, required this.leftovers});

  /// The size of the files that left the device.
  final int freedBytes;

  /// Files that could not be deleted yet; the next start tries again.
  final int leftovers;
}

/// Nothing was changed.
final class KeepCopyRefused extends KeepCopyResult {
  const KeepCopyRefused(this.reason);

  final KeepCopyRefusal reason;
}

/// Finds the books that hold copies, and carries out what the listener chose.
final class BookCopyKeeper {
  BookCopyKeeper({
    required LibraryDatabase database,
    required LibraryRepository repository,
    required this._resolver,
    required ImportFileSystem fileSystem,
    this._features,
    this._documents,
    this._linkedReader,
    this._release,
    this._hook,
  }) : _db = database,
       _repo = repository,
       _fs = fileSystem;

  final LibraryDatabase _db;
  final LibraryRepository _repo;
  final StorageResolver _resolver;
  final ImportFileSystem _fs;
  final LibraryFeatureRegistry? _features;
  final DocumentAccess? _documents;
  final LinkedDocumentReader? _linkedReader;
  final ReleaseBook? _release;

  /// Called after each group of statements; a test throws from it.
  final WriteStepHook? _hook;

  final _decided = StreamController<void>.broadcast();
  final Map<String, Future<KeepCopyResult>> _running = {};

  /// The settings key that remembers "Keep both" for a book.
  static String decisionKey(String bookId) => 'book.$bookId.copies';

  /// The settings key that lists the files a removed copy left, relative to
  /// the book's directory (JSON).
  static String removedKey(String bookId) => 'book.$bookId.removed';

  /// Ends [watchUndecided].
  Future<void> dispose() => _decided.close();

  /// Whether the listener already chose to keep every copy in [copies].
  Future<bool> isDecided(String bookId, BookCopies copies) async =>
      await _setting(decisionKey(bookId)) == copies.signature;

  /// Remembers "Keep both" for the files in [copies]; other files ask again.
  Future<void> keepAll(String bookId, BookCopies copies) async {
    await _write(decisionKey(bookId), copies.signature);
    if (!_decided.isClosed) _decided.add(null);
  }

  /// The books that hold copies the listener was not asked about yet, by id:
  /// now and after each change of the book files or of an answer.
  Stream<Map<String, BookCopies>> watchUndecided() {
    late final StreamController<Map<String, BookCopies>> out;
    final subscriptions = <StreamSubscription<void>>[];
    var running = false;
    var again = false;
    Future<void> look() async {
      again = true;
      if (running) return;
      running = true;
      while (again && !out.isClosed) {
        again = false;
        try {
          final found = await findUndecided();
          if (!out.isClosed) out.add(found);
        } on Object catch (e, s) {
          if (!out.isClosed) out.addError(e, s);
        }
      }
      running = false;
    }

    out = StreamController(
      onListen: () {
        subscriptions
          ..add(
            _db
                .tableUpdates(TableUpdateQuery.onTable(_db.bookParts))
                .listen((_) => unawaited(look())),
          )
          ..add(_decided.stream.listen((_) => unawaited(look())));
        unawaited(look());
      },
      onCancel: () async {
        for (final s in subscriptions) {
          await s.cancel();
        }
        unawaited(out.close());
      },
    );
    return out.stream;
  }

  /// See [watchUndecided]. One grouped query leaves the few books whose
  /// titles repeat; only those are read.
  Future<Map<String, BookCopies>> findUndecided() async {
    final rows = await _db
        .customSelect(
          'SELECT c.book_id AS id FROM chapters c '
          'WHERE c.book_id IN (SELECT book_id FROM book_parts '
          'GROUP BY book_id HAVING count(*) >= 2) '
          'GROUP BY c.book_id HAVING count(*) >= ?1 '
          'AND count(DISTINCT lower(trim(c.title))) * 2 <= count(*)',
          variables: [Variable.withInt(2 * BookCopyLimits.minDistinctLengths)],
          readsFrom: {_db.chapters, _db.bookParts},
        )
        .get();
    final found = <String, BookCopies>{};
    for (final r in rows) {
      final id = r.read<String>('id');
      final details = await _repo.getBook(id);
      final copies = details == null ? null : findBookCopies(details);
      if (copies != null && !await isDecided(id, copies)) found[id] = copies;
    }
    return found;
  }

  /// Keeps copy [kept] of [asked] (what the listener saw) and removes the
  /// others: see design D18 for the order. Never throws. A second call for
  /// the same book while one runs gets the result of the first.
  Future<KeepCopyResult> keepOnly(
    String bookId,
    BookCopies asked, {
    required int kept,
  }) => _running[bookId] ??= _keepOnly(bookId, asked, kept).whenComplete(() {
    // A block: returning the removed future would make it wait for itself.
    unawaited(_running.remove(bookId));
  });

  Future<KeepCopyResult> _keepOnly(
    String bookId,
    BookCopies asked,
    int kept,
  ) async {
    final String? hash;
    try {
      final (refusal, _) = await _check(bookId, asked);
      if (refusal != null) return KeepCopyRefused(refusal);
      final files = asked.copies[kept].files;
      if (!await _present(bookId, files)) {
        return const KeepCopyRefused(KeepCopyRefusal.keptFileMissing);
      }
      hash = await _hashOf(bookId, files);
    } on Object {
      return const KeepCopyRefused(KeepCopyRefusal.failed);
    }
    final Future<void> Function()? restore;
    try {
      restore = await _release?.call(bookId);
    } on Object {
      return const KeepCopyRefused(KeepCopyRefusal.failed);
    }
    KeepCopyRefusal? refusal;
    try {
      refusal = await _db.transaction(() => _commit(bookId, asked, kept, hash));
    } on Object {
      refusal = KeepCopyRefusal.failed;
    }
    try {
      await restore?.call();
    } on Object {
      // The place is stored; the listener can open the book again.
    }
    if (refusal != null) return KeepCopyRefused(refusal);
    final removed = [
      for (final c in asked.copies)
        if (c.index != kept) ...c.files,
    ];
    await GrantReleaser(
      _repo,
      _documents,
    ).releaseUnused({for (final f in removed) ?f.link?.grantUri});
    final left = (await _deleteRemoved(bookId)).toSet();
    return KeepCopyDone(
      freedBytes: removed.fold(
        0,
        (sum, f) => f.link != null || left.contains(f.relativePath)
            ? sum
            : sum + f.sizeBytes,
      ),
      leftovers: left.length,
    );
  }

  /// Whether the book is still the one the listener was asked about.
  Future<(KeepCopyRefusal?, BookDetails?)> _check(
    String bookId,
    BookCopies asked,
  ) async {
    final details = await _repo.getBook(bookId);
    if (details == null) return (KeepCopyRefusal.notFound, null);
    if (findBookCopies(details)?.signature != asked.signature) {
      return (KeepCopyRefusal.changed, null);
    }
    final open =
        await (_db.select(_db.downloads)..where(
              (t) =>
                  t.bookId.equals(bookId) &
                  t.kind.equalsValue(DownloadKind.audiobook) &
                  t.state.equalsValue(DownloadEntryState.finished).not(),
            ))
            .get();
    if (open.isNotEmpty) return (KeepCopyRefusal.downloading, null);
    return (null, details);
  }

  Future<void> _step(String name) async => _hook?.call(name);

  Future<KeepCopyRefusal?> _commit(
    String bookId,
    BookCopies asked,
    int kept,
    String? hash,
  ) async {
    final (refusal, details) = await _check(bookId, asked);
    if (refusal != null) return refusal;
    // The rows of now: their ids are the ones to write.
    final copies = findBookCopies(details!)!;
    final keep = copies.copies[kept];
    int map(int positionMs) => copies.mapPosition(positionMs, kept: kept);

    await _mapProgress(bookId, map, keep.durationMs);
    await _mapPlayed(bookId, copies, kept);
    // Their chapters get other numbers; they can be made again.
    await _db.dropSummaries(bookId);
    await _db.dropAudioTextMaps(bookId);
    await _features?.runPositionsMapped(_db, bookId, map);
    await _step('positions-moved');
    await mergeCopyMatches(
      _db,
      bookId: bookId,
      copies: copies.copies.length,
      length: keep.chapters.length,
      kept: kept,
      keptLengthsMs: [for (final c in keep.chapters) c.endMs - c.startMs],
    );
    await _step('matches-merged');

    final others = [
      for (final c in copies.copies)
        if (c.index != kept) c,
    ];
    for (final c in others) {
      for (final f in c.files) {
        await (_db.delete(_db.bookParts)..where((t) => t.id.equals(f.id))).go();
      }
      for (final chapter in c.chapters) {
        await (_db.delete(
          _db.chapters,
        )..where((t) => t.id.equals(chapter.id))).go();
      }
    }
    await _step('copies-removed');
    // Upwards, so that no two rows ever share a number.
    for (var i = 0; i < keep.files.length; i++) {
      await (_db.update(_db.bookParts)
            ..where((t) => t.id.equals(keep.files[i].id)))
          .write(BookPartsCompanion(partIndex: Value(i)));
    }
    for (var i = 0; i < keep.chapters.length; i++) {
      final c = keep.chapters[i];
      await (_db.update(_db.chapters)..where((t) => t.id.equals(c.id))).write(
        ChaptersCompanion(
          chapterIndex: Value(i),
          startMs: Value(c.startMs - keep.startMs),
          endMs: Value(c.endMs - keep.startMs),
        ),
      );
    }
    await _trimDownload(bookId, details.files.length, keep.files);
    // Also tells every list of books that this one changed.
    await (_db.update(_db.items)..where((t) => t.id.equals(bookId))).write(
      ItemsCompanion(contentHash: Value(hash)),
    );
    if (keep.files.length < 2) await _write('book.$bookId.bound', null);
    await _write(decisionKey(bookId), null);
    final paths = {
      ...await _removedPaths(bookId),
      for (final c in others)
        for (final f in c.files)
          if (f.link == null) f.relativePath,
    };
    if (paths.isNotEmpty) {
      await _write(removedKey(bookId), jsonEncode(paths.toList()));
    }
    await _step('book-written');
    return null;
  }

  Future<void> _mapProgress(
    String bookId,
    int Function(int) map,
    int durationMs,
  ) async {
    final row = await (_db.select(
      _db.progress,
    )..where((t) => t.bookId.equals(bookId))).getSingleOrNull();
    if (row == null) return;
    final before = row.positionBeforeFinishMs;
    await (_db.update(
      _db.progress,
    )..where((t) => t.bookId.equals(bookId))).write(
      ProgressCompanion(
        positionMs: Value(row.finished ? durationMs : map(row.positionMs)),
        positionBeforeFinishMs: Value(before == null ? null : map(before)),
      ),
    );
  }

  /// What was played of any copy was played of the kept one. Chapter by
  /// chapter, because the copies differ a little in length.
  Future<void> _mapPlayed(String bookId, BookCopies copies, int kept) async {
    final played = await readPlayedRows(_db, bookId);
    if (played.isEmpty) return;
    int map(int positionMs) => copies.mapPosition(positionMs, kept: kept);
    final mapped = <PlayedSpan>[];
    for (final copy in copies.copies) {
      for (final c in copy.chapters) {
        for (final s in played) {
          final start = max(s.startMs, c.startMs);
          final end = min(s.endMs, c.endMs);
          if (start >= end) continue;
          mapped.add(PlayedSpan(map(start), map(end - 1) + 1));
        }
      }
    }
    await clearPlayedRows(_db, bookId);
    await addPlayedRows(_db, bookId, mapped);
  }

  /// Takes the files that go out of the list of the book's finished download,
  /// when it has one row per file of the book.
  Future<void> _trimDownload(
    String bookId,
    int fileCount,
    List<BookFile> keep,
  ) async {
    final entry = await (_db.select(
      _db.downloads,
    )..where((t) => t.bookId.equals(bookId))).getSingleOrNull();
    if (entry == null) return;
    final rows =
        await (_db.select(_db.downloadFiles)
              ..where((t) => t.entryId.equals(entry.id))
              ..orderBy([(t) => OrderingTerm.asc(t.ordinal)]))
            .get();
    if (rows.length != fileCount) return;
    final ordinals = [for (final f in keep) rows[f.index].ordinal];
    await (_db.delete(_db.downloadFiles)..where(
          (t) => t.entryId.equals(entry.id) & t.ordinal.isNotIn(ordinals),
        ))
        .go();
    for (var i = 0; i < ordinals.length; i++) {
      await (_db.update(_db.downloadFiles)..where(
            (t) => t.entryId.equals(entry.id) & t.ordinal.equals(ordinals[i]),
          ))
          .write(DownloadFilesCompanion(ordinal: Value(i)));
    }
  }

  // -- files ------------------------------------------------------------------

  String? _path(String bookId, String relativePath) => _resolver
      .tryResolveStored('${ImportLayout.booksDirectory}/$bookId/$relativePath');

  /// Whether every one of [files] is there, whole.
  Future<bool> _present(String bookId, List<BookFile> files) async {
    final uris = [for (final f in files) ?f.link?.documentUri];
    if (uris.isNotEmpty) {
      final documents = _documents;
      if (documents == null) return false;
      final stats = await documents.stat(uris);
      if (stats.length != uris.length || !stats.every((s) => s.isOk)) {
        return false;
      }
    }
    for (final f in files) {
      if (f.link != null) continue;
      final path = _path(bookId, f.relativePath);
      final info = path == null ? null : await _fs.stat(path);
      if (info == null || !info.isFile) return false;
      if (f.sizeBytes > 0 && info.sizeBytes != f.sizeBytes) return false;
    }
    return true;
  }

  /// The content hash of a book of [files]; null when it cannot be read (the
  /// book is then not recognised as a duplicate, which is better than
  /// carrying the hash of files that are gone).
  Future<String?> _hashOf(String bookId, List<BookFile> files) async {
    try {
      final hashes = <String>[];
      for (final f in files) {
        final link = f.link;
        if (link == null) {
          final path = _path(bookId, f.relativePath)!;
          hashes.add(await partialContentHash(_fs, path, f.sizeBytes));
          continue;
        }
        final documents = _documents;
        final reader = _linkedReader;
        if (documents == null || reader == null) return null;
        final opened = await documents.open(link.documentUri);
        try {
          final chunks = reader.chunks(link.documentUri, opened);
          try {
            hashes.add(await partialContentHashOf(chunks, f.sizeBytes));
          } finally {
            await chunks.close();
          }
        } finally {
          await documents.close(opened.handle);
        }
      }
      return bookContentHash(hashes);
    } on Object {
      return null;
    }
  }

  /// Deletes the files that removed copies left, for every book. Call once on
  /// start. Never throws.
  Future<void> sweep() async {
    try {
      final rows = await _db
          .customSelect(
            "SELECT key FROM settings WHERE key LIKE 'book.%.removed'",
          )
          .get();
      for (final r in rows) {
        final key = r.read<String>('key');
        await _deleteRemoved(
          key.substring('book.'.length, key.length - '.removed'.length),
        );
      }
    } on Object {
      // Tried again at the next start.
    }
  }

  /// Deletes the remembered files of [bookId] and returns those still there.
  /// A path that a file of the book uses is never deleted.
  Future<List<String>> _deleteRemoved(String bookId) async {
    final left = <String>[];
    var paths = const <String>[];
    try {
      paths = await _removedPaths(bookId);
      if (paths.isEmpty) return left;
      final details = await _repo.getBook(bookId);
      final used = {
        for (final f in details?.files ?? const <BookFile>[])
          if (f.link == null) RelativePath.tryParse(f.relativePath)?.value,
      };
      final directory = await _bookDirectory(bookId);
      for (final p in paths) {
        final value = RelativePath.tryParse(p)?.value;
        if (value == null || directory == null || used.contains(value)) {
          continue;
        }
        try {
          await _fs.delete(_path(bookId, value)!);
        } on Object {
          left.add(p);
        }
      }
      await _write(removedKey(bookId), left.isEmpty ? null : jsonEncode(left));
      return left;
    } on Object {
      return paths;
    }
  }

  /// The real directory of the book, or null when it is not there. Throws
  /// when a link leads it outside the storage root.
  Future<String?> _bookDirectory(String bookId) async {
    final path = _resolver.resolve(ImportLayout.bookDirectory(bookId));
    if (await _fs.stat(path) == null) return null;
    final root = await _fs.resolveLinks(_resolver.root.path);
    final real = await _fs.resolveLinks(path);
    if (!real.startsWith('$root/') && !real.startsWith('$root\\')) {
      throw const ImportIoException(
        ImportIoErrorKind.other,
        'The book directory leads outside the storage root.',
      );
    }
    return real;
  }

  Future<List<String>> _removedPaths(String bookId) async {
    final raw = await _setting(removedKey(bookId));
    if (raw == null) return const [];
    try {
      return [for (final p in jsonDecode(raw) as List<Object?>) p! as String];
    } on Object {
      return const [];
    }
  }

  // -- settings ---------------------------------------------------------------

  Future<String?> _setting(String key) async => (await (_db.select(
    _db.settings,
  )..where((t) => t.key.equals(key))).getSingleOrNull())?.value;

  Future<void> _write(String key, String? value) => value == null
      ? (_db.delete(_db.settings)..where((t) => t.key.equals(key))).go()
      : _db
            .into(_db.settings)
            .insertOnConflictUpdate(
              SettingsCompanion.insert(key: key, value: value),
            );
}
