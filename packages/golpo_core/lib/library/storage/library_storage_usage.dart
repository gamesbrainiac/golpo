/// Disk space used per book and by the library (add-library, "Storage used
/// per book"; design L1 to L11).
///
/// Works offline and without opening audio files: every part's size was
/// stored at import time (`book_parts.size_bytes`), so audio costs one SQL
/// aggregate. Only covers and companion text folders are measured on disk,
/// because their sizes are not stored per file (no schema change is needed).
library;

import 'package:drift/drift.dart';

import '../../src/companion/ingest/ingest_pipeline.dart' show TextIngestLayout;
import '../db/library_database.dart';
import '../import/import_file_system.dart';
import '../relative_path.dart';
import '../storage_root.dart';

/// The space one book takes.
final class BookStorage {
  const BookStorage({
    required this.bookId,
    required this.title,
    required this.ownedBytes,
    required this.linkedBytes,
    required this.isLinked,
    this.companionTextBytes = 0,
  });

  final String bookId;
  final String title;

  /// Bytes Golpo stores for the book: copied audio plus the cover.
  final int ownedBytes;

  /// Bytes of linked audio, which lives in the user's own files.
  final int linkedBytes;

  /// Whether any part is linked (the book is listed as stored in the user's
  /// files).
  final bool isLinked;

  /// The "Companion text" line: the linked text's stored original plus its
  /// converted cache, measured on disk (0 for no text, a missing folder or
  /// an unreadable entry).
  final int companionTextBytes;

  /// Everything the book's files take, wherever they are.
  int get totalBytes => ownedBytes + linkedBytes + companionTextBytes;

  /// The size to show for the book: the linked audio for a linked book, the
  /// owned bytes otherwise, plus the companion text.
  int get shownBytes =>
      (isLinked ? ownedBytes + linkedBytes : ownedBytes) + companionTextBytes;
}

/// The library totals.
final class StorageSummary {
  const StorageSummary({
    required this.golpoBytes,
    required this.linkedBytes,
    required this.copiedBookCount,
    required this.linkedBookCount,
    this.companionTextBytes = 0,
  });

  /// The space Golpo uses: copied audio and covers of every book. Linked
  /// audio is never in here.
  final int golpoBytes;

  /// Bytes of linked audio, shown apart for information.
  final int linkedBytes;

  final int copiedBookCount;
  final int linkedBookCount;

  /// The "Companion text" line of the total: every stored text (linked to a
  /// book or unlinked and kept), original plus converted cache.
  final int companionTextBytes;

  /// Golpo's own bytes including the companion texts.
  int get totalGolpoBytes => golpoBytes + companionTextBytes;
}

/// The books and the total of stored companion texts, from one load.
final class _Loaded {
  const _Loaded(this.books, this.textTotal);

  final List<BookStorage> books;
  final int textTotal;
}

/// Reads storage usage from the library database and the covers directory.
///
/// A cover that is missing or unreadable counts as 0 bytes. An audio part
/// whose file has gone still counts its stored size (the missing-file flow
/// owns that state; the screen need not touch every file).
final class LibraryStorageUsage {
  LibraryStorageUsage({
    required LibraryDatabase database,
    required ImportFileSystem fileSystem,
    required this._resolver,
    this.statConcurrency = 32,
  }) : _db = database,
       _fs = fileSystem;

  final LibraryDatabase _db;
  final ImportFileSystem _fs;
  final StorageResolver _resolver;

  /// How many covers are measured at once.
  final int statConcurrency;

  /// The usage of [bookId], or null for an unknown id or a folder.
  Future<BookStorage?> bookUsage(String bookId) async {
    final all = (await _load(onlyId: bookId)).books;
    return all.isEmpty ? null : all.first;
  }

  /// Totals over every book, and every stored companion text (linked or
  /// unlinked).
  Future<StorageSummary> summary() async {
    final loaded = await _load();
    var golpo = 0;
    var linked = 0;
    var linkedBooks = 0;
    for (final b in loaded.books) {
      golpo += b.ownedBytes;
      linked += b.linkedBytes;
      if (b.isLinked) linkedBooks++;
    }
    return StorageSummary(
      golpoBytes: golpo,
      linkedBytes: linked,
      copiedBookCount: loaded.books.length - linkedBooks,
      linkedBookCount: linkedBooks,
      companionTextBytes: loaded.textTotal,
    );
  }

  /// One page of the books of one kind, largest first (ties by title, then
  /// id, so pages never skip or repeat): copied books by [BookStorage.ownedBytes]
  /// when [linked] is false, linked books by [BookStorage.linkedBytes] when
  /// true. Skips [offset] and returns at most [limit] (all when null).
  Future<List<BookStorage>> listBooks({
    bool linked = false,
    int offset = 0,
    int? limit,
  }) async {
    final books = [
      for (final b in (await _load()).books)
        if (b.isLinked == linked) b,
    ];
    int size(BookStorage b) =>
        (linked ? b.linkedBytes : b.ownedBytes) + b.companionTextBytes;
    books.sort((a, b) {
      final bySize = size(b).compareTo(size(a));
      if (bySize != 0) return bySize;
      final byTitle = a.title.toLowerCase().compareTo(b.title.toLowerCase());
      return byTitle != 0 ? byTitle : a.bookId.compareTo(b.bookId);
    });
    final end = limit == null ? books.length : offset + limit;
    if (offset >= books.length) return const [];
    return books.sublist(offset, end > books.length ? books.length : end);
  }

  Future<_Loaded> _load({String? onlyId}) async {
    // One aggregate for all audio: no per-book or per-file query.
    final rows = await _db
        .customSelect(
          'SELECT i.id AS id, i.title AS title, i.cover_path AS cover_path, '
          'COALESCE(SUM(CASE WHEN p.document_uri IS NULL '
          'THEN p.size_bytes ELSE 0 END), 0) AS owned, '
          'COALESCE(SUM(CASE WHEN p.document_uri IS NOT NULL '
          'THEN p.size_bytes ELSE 0 END), 0) AS linked, '
          'COALESCE(MAX(p.document_uri IS NOT NULL), 0) AS is_linked '
          'FROM items i LEFT JOIN book_parts p ON p.book_id = i.id '
          "WHERE i.kind = 'book' ${onlyId == null ? '' : 'AND i.id = ?1 '}"
          'GROUP BY i.id',
          variables: [if (onlyId != null) Variable.withString(onlyId)],
          readsFrom: {_db.items, _db.bookParts},
        )
        .get();
    final covers = <int>[
      for (var i = 0; i < rows.length; i += statConcurrency)
        ...await Future.wait([
          for (final r in rows.skip(i).take(statConcurrency))
            _coverBytes(r.read<String?>('cover_path')),
        ]),
    ];
    final textBytes = await _textBytesByBook();
    return _Loaded([
      for (var i = 0; i < rows.length; i++)
        BookStorage(
          bookId: rows[i].read<String>('id'),
          title: rows[i].read<String>('title'),
          ownedBytes: rows[i].read<int>('owned') + covers[i],
          linkedBytes: rows[i].read<int>('linked'),
          isLinked: rows[i].read<int>('is_linked') != 0,
          companionTextBytes: textBytes.byBook[rows[i].read<String>('id')] ?? 0,
        ),
    ], textBytes.total);
  }

  /// Measures every companion text once: the per-book bytes (keyed by the
  /// linked book) and the total over all stored texts.
  Future<({Map<String, int> byBook, int total})> _textBytesByBook() async {
    final rows = await _db.select(_db.companionTexts).get();
    final byBook = <String, int>{};
    var total = 0;
    for (final t in rows) {
      final bytes = await _textBytes(t.id, t.size);
      total += bytes;
      final bookId = t.bookId;
      if (bookId != null) byBook[bookId] = (byBook[bookId] ?? 0) + bytes;
    }
    return (byBook: byBook, total: total);
  }

  /// The bytes of `Texts/<textId>`: every file below it, measured without
  /// following a link out of `Texts/`. A missing folder counts 0; a folder
  /// that exists but cannot be read counts [recordedSize]; an entry that
  /// cannot be read or leads outside the folder counts 0. Never throws.
  Future<int> _textBytes(String textId, int recordedSize) async {
    final relative = RelativePath.tryParse(
      '${TextIngestLayout.textsDirectory}/$textId',
    );
    if (relative == null) return 0;
    try {
      final dir = _resolver.resolve(relative);
      final info = await _fs.stat(dir);
      if (info == null || info.isFile) return 0;
      final realTexts = await _fs.resolveLinks(
        _resolver.resolve(RelativePath.parse(TextIngestLayout.textsDirectory)),
      );
      final realDir = await _fs.resolveLinks(dir);
      if (!realDir.startsWith('$realTexts/')) return 0;
      return await _folderBytes(dir, realDir, depth: 0);
    } on Object {
      return recordedSize;
    }
  }

  static const _maxTextDepth = 4;

  /// The bytes below [dir] (whose real path is [realDir]). Entries that
  /// cannot be read, or whose real path is outside [realDir], count 0.
  Future<int> _folderBytes(
    String dir,
    String realDir, {
    required int depth,
  }) async {
    if (depth > _maxTextDepth) return 0;
    var total = 0;
    final names = await _fs.list(dir);
    for (final name in names) {
      final path = '$dir/$name';
      try {
        final real = await _fs.resolveLinks(path);
        if (!real.startsWith('$realDir/')) continue;
        final info = await _fs.stat(path);
        if (info == null) continue;
        total += info.isFile
            ? info.sizeBytes
            : await _folderBytes(path, real, depth: depth + 1);
      } on Object {
        // Unreadable entry: counts 0.
      }
    }
    return total;
  }

  Future<int> _coverBytes(String? coverPath) async {
    if (coverPath == null) return 0;
    final path = RelativePath.tryParse(coverPath);
    if (path == null) return 0;
    try {
      final info = await _fs.stat(_resolver.resolve(path));
      return info != null && info.isFile ? info.sizeBytes : 0;
    } on Object {
      return 0;
    }
  }
}
