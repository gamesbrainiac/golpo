/// Disk space used per book and by the library (add-library, "Storage used
/// per book"; design L1 to L11).
///
/// Works offline and without opening audio files: every part's size was
/// stored at import time (`book_parts.size_bytes`), so audio costs one SQL
/// aggregate. Only covers are measured, with one `stat` each, because their
/// size is not stored (no schema change is needed).
library;

import 'package:drift/drift.dart';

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

  /// Everything the book's files take, wherever they are.
  int get totalBytes => ownedBytes + linkedBytes;

  /// The size to show for the book: the linked audio for a linked book, the
  /// owned bytes otherwise.
  int get shownBytes => isLinked ? totalBytes : ownedBytes;
}

/// The library totals.
final class StorageSummary {
  const StorageSummary({
    required this.golpoBytes,
    required this.linkedBytes,
    required this.copiedBookCount,
    required this.linkedBookCount,
  });

  /// The space Golpo uses: copied audio and covers of every book. Linked
  /// audio is never in here.
  final int golpoBytes;

  /// Bytes of linked audio, shown apart for information.
  final int linkedBytes;

  final int copiedBookCount;
  final int linkedBookCount;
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
    final all = await _load(onlyId: bookId);
    return all.isEmpty ? null : all.first;
  }

  /// Totals over every book.
  Future<StorageSummary> summary() async {
    final all = await _load();
    var golpo = 0;
    var linked = 0;
    var linkedBooks = 0;
    for (final b in all) {
      golpo += b.ownedBytes;
      linked += b.linkedBytes;
      if (b.isLinked) linkedBooks++;
    }
    return StorageSummary(
      golpoBytes: golpo,
      linkedBytes: linked,
      copiedBookCount: all.length - linkedBooks,
      linkedBookCount: linkedBooks,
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
      for (final b in await _load())
        if (b.isLinked == linked) b,
    ];
    int size(BookStorage b) => linked ? b.linkedBytes : b.ownedBytes;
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

  Future<List<BookStorage>> _load({String? onlyId}) async {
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
    return [
      for (var i = 0; i < rows.length; i++)
        BookStorage(
          bookId: rows[i].read<String>('id'),
          title: rows[i].read<String>('title'),
          ownedBytes: rows[i].read<int>('owned') + covers[i],
          linkedBytes: rows[i].read<int>('linked'),
          isLinked: rows[i].read<int>('is_linked') != 0,
        ),
    ];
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
