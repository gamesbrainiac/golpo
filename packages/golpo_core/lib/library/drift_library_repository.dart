/// Drift implementation of [LibraryRepository].
library;

import 'dart:async';
import 'dart:math';

import 'package:drift/drift.dart';

import '../src/companion/link/preserved_book_data.dart';
import 'book_metadata.dart';
import 'db/book_detail_rows.dart';
import 'db/library_database.dart';
import 'db/library_feature.dart';
import 'db/tables.dart';
import 'library_filter.dart';
import 'library_repository.dart';
import 'library_sort.dart';
import 'models.dart';
import 'normalize.dart';
import 'relative_path.dart';

/// Produces a new unique identifier.
typedef IdGenerator = String Function();

/// Called inside a write transaction after each statement group, with a label
/// such as `book-inserted`. Throwing from it aborts and rolls back the whole
/// transaction; tests use it to simulate a crash between two statements.
typedef WriteStepHook = FutureOr<void> Function(String step);

/// Generates RFC 4122 version 4 UUIDs from a secure random source (pure
/// Dart, so the library needs no `uuid` dependency).
String generateUuidV4([Random? random]) {
  final rng = random ?? Random.secure();
  final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')];
  return '${hex.sublist(0, 4).join()}-${hex.sublist(4, 6).join()}-'
      '${hex.sublist(6, 8).join()}-${hex.sublist(8, 10).join()}-'
      '${hex.sublist(10).join()}';
}

/// [LibraryRepository] on a [LibraryDatabase].
///
/// Ordering strategy: dense integer positions. The children of a folder
/// always hold `sortOrder` 0..n-1 in display order, and any insert, move,
/// reorder or delete rewrites the affected sibling lists inside the same
/// transaction as the change itself. Ties cannot occur, and the order is read
/// back with `ORDER BY sortOrder, id`.
class DriftLibraryRepository implements LibraryRepository {
  /// Creates a repository over [db].
  ///
  /// [idGenerator] defaults to [generateUuidV4], [clock] to `DateTime.now`.
  /// [writeStepHook] exists for crash simulation in tests.
  DriftLibraryRepository(
    this._db, {
    IdGenerator? idGenerator,
    DateTime Function()? clock,
    WriteStepHook? writeStepHook,
    this._features,
  }) : _newId = idGenerator ?? generateUuidV4,
       _now = clock ?? DateTime.now,
       _hook = writeStepHook;

  final LibraryDatabase _db;
  final IdGenerator _newId;
  final DateTime Function() _now;
  final WriteStepHook? _hook;
  final LibraryFeatureRegistry? _features;

  /// The clock reading cut to whole seconds, the precision Drift stores, so a
  /// returned item equals the one read back.
  DateTime _timestamp() {
    final ms = _now().millisecondsSinceEpoch;
    return DateTime.fromMillisecondsSinceEpoch(ms - ms % 1000);
  }

  Future<void> _step(String name) async => _hook?.call(name);

  @override
  Future<LibraryBook> createBook(NewBook book) => _db.transaction(() async {
    final title = _validTitle(book.title);
    final coverPath = book.coverPath == null
        ? null
        : RelativePath.parse(book.coverPath!).value;
    final filePaths = [
      for (final f in book.files) RelativePath.parse(f.relativePath).value,
    ];
    final id = book.id ?? _newId();
    if (await _row(id) != null) {
      throw LibraryException(
        LibraryErrorKind.duplicateId,
        'An item with id $id already exists.',
      );
    }
    await _requireFolder(book.parentId);
    final position = await _childCount(book.parentId);
    final addedAt = _timestamp();
    await _db
        .into(_db.items)
        .insert(
          ItemsCompanion.insert(
            id: id,
            kind: ItemKind.book,
            title: title,
            addedAt: addedAt,
            parentId: Value(book.parentId),
            sortOrder: Value(position),
            titleNormalized: Value(normalizeTitle(title)),
            author: Value(book.author),
            authorNormalized: Value(normalizeTitle(book.author ?? '')),
            coverPath: Value(coverPath),
            sourceId: Value(book.sourceId),
            sourceUrl: Value(book.sourceUrl),
            contentHash: Value(book.contentHash),
          ),
        );
    await _step('book-inserted');
    for (var i = 0; i < book.files.length; i++) {
      final file = book.files[i];
      await _db
          .into(_db.bookParts)
          .insert(
            BookPartsCompanion.insert(
              id: _newId(),
              bookId: id,
              partIndex: i,
              relativePath: filePaths[i],
              durationMs: Value(file.durationMs),
              sizeBytes: Value(file.sizeBytes),
              documentUri: Value(file.link?.documentUri),
              grantUri: Value(file.link?.grantUri),
              displayName: Value(file.link?.displayName),
              modifiedAtMs: Value(file.link?.modifiedAt.millisecondsSinceEpoch),
            ),
          );
    }
    await _recordGrants(book.files);
    await _step('files-inserted');
    for (var i = 0; i < book.chapters.length; i++) {
      final chapter = book.chapters[i];
      await _db
          .into(_db.chapters)
          .insert(
            ChaptersCompanion.insert(
              id: _newId(),
              bookId: id,
              chapterIndex: i,
              title: chapter.title,
              startMs: chapter.startMs,
              endMs: chapter.endMs,
            ),
          );
    }
    await _step('chapters-inserted');
    return LibraryBook(
      id: id,
      parentId: book.parentId,
      sortOrder: position,
      title: title,
      addedAt: addedAt,
      author: book.author,
      coverPath: book.coverPath,
      sourceId: book.sourceId,
      sourceUrl: book.sourceUrl,
      contentHash: book.contentHash,
      isLinked: book.files.any((f) => f.link != null),
    );
  });

  @override
  Future<LibraryFolder> createFolder({
    required String title,
    String? parentId,
  }) => _db.transaction(() => _createFolder(title, parentId));

  /// The body of [createFolder], inside the caller's transaction.
  Future<LibraryFolder> _createFolder(String title, String? parentId) async {
    final valid = _validFolderName(title);
    await _requireFolder(parentId);
    await _requireFreeFolderName(parentId, valid);
    final id = _newId();
    final position = await _childCount(parentId);
    final addedAt = _timestamp();
    await _db
        .into(_db.items)
        .insert(
          ItemsCompanion.insert(
            id: id,
            kind: ItemKind.folder,
            title: valid,
            addedAt: addedAt,
            parentId: Value(parentId),
            sortOrder: Value(position),
            titleNormalized: Value(normalizeTitle(valid)),
          ),
        );
    await _step('folder-inserted');
    return LibraryFolder(
      id: id,
      parentId: parentId,
      sortOrder: position,
      title: valid,
      addedAt: addedAt,
    );
  }

  @override
  Future<List<LibraryBook>> findBooksByContentHash(String contentHash) async {
    final rows =
        await (_db.select(_db.items)
              ..where(
                (t) =>
                    t.contentHash.equals(contentHash) &
                    t.kind.equalsValue(ItemKind.book),
              )
              ..orderBy([
                (t) => OrderingTerm.asc(t.addedAt),
                (t) => OrderingTerm.asc(t.id),
              ]))
            .get();
    final linked = await _linkedAmong([for (final r in rows) r.id]);
    return [for (final row in rows) _toItem(row, linked) as LibraryBook];
  }

  @override
  Future<LibraryBook> replaceBookContent(
    String bookId, {
    required String contentHash,
    required List<NewBookFile> files,
    required List<NewBookChapter> chapters,
  }) => _db.transaction(() async {
    final row = await _requireRow(bookId);
    if (row.kind != ItemKind.book) {
      throw LibraryException(
        LibraryErrorKind.notFound,
        'Item $bookId is a folder, not a book.',
      );
    }
    final filePaths = [
      for (final f in files) RelativePath.parse(f.relativePath).value,
    ];
    await (_db.delete(
      _db.bookParts,
    )..where((t) => t.bookId.equals(bookId))).go();
    await (_db.delete(
      _db.chapters,
    )..where((t) => t.bookId.equals(bookId))).go();
    await _step('content-cleared');
    var duration = 0;
    for (var i = 0; i < files.length; i++) {
      duration += files[i].durationMs;
      await _db
          .into(_db.bookParts)
          .insert(
            BookPartsCompanion.insert(
              id: _newId(),
              bookId: bookId,
              partIndex: i,
              relativePath: filePaths[i],
              durationMs: Value(files[i].durationMs),
              sizeBytes: Value(files[i].sizeBytes),
              documentUri: Value(files[i].link?.documentUri),
              grantUri: Value(files[i].link?.grantUri),
              displayName: Value(files[i].link?.displayName),
              modifiedAtMs: Value(
                files[i].link?.modifiedAt.millisecondsSinceEpoch,
              ),
            ),
          );
    }
    await _recordGrants(files);
    for (var i = 0; i < chapters.length; i++) {
      final chapter = chapters[i];
      await _db
          .into(_db.chapters)
          .insert(
            ChaptersCompanion.insert(
              id: _newId(),
              bookId: bookId,
              chapterIndex: i,
              title: chapter.title,
              startMs: chapter.startMs,
              endMs: chapter.endMs,
            ),
          );
    }
    await _step('content-inserted');
    await (_db.update(_db.items)..where((t) => t.id.equals(bookId))).write(
      ItemsCompanion(contentHash: Value(contentHash)),
    );
    final progress = await (_db.select(
      _db.progress,
    )..where((t) => t.bookId.equals(bookId))).getSingleOrNull();
    if (progress != null && duration > 0) {
      int clamp(int v) => v > duration ? duration : v;
      final before = progress.positionBeforeFinishMs;
      await (_db.update(
        _db.progress,
      )..where((t) => t.bookId.equals(bookId))).write(
        ProgressCompanion(
          positionMs: Value(
            progress.finished ? duration : clamp(progress.positionMs),
          ),
          positionBeforeFinishMs: Value(before == null ? null : clamp(before)),
        ),
      );
    }
    await _step('progress-clamped');
    return (await _itemOf((await _row(bookId))!)) as LibraryBook;
  });

  @override
  Future<LibraryItem?> getItem(String id) async {
    final row = await _row(id);
    return row == null ? null : _itemOf(row);
  }

  @override
  Future<BookDetails?> getBook(String id) async {
    final row = await _row(id);
    if (row == null || row.kind != ItemKind.book) return null;
    final parts =
        await (_db.select(_db.bookParts)
              ..where((t) => t.bookId.equals(id))
              ..orderBy([(t) => OrderingTerm.asc(t.partIndex)]))
            .get();
    final chapters =
        await (_db.select(_db.chapters)
              ..where((t) => t.bookId.equals(id))
              ..orderBy([(t) => OrderingTerm.asc(t.chapterIndex)]))
            .get();
    return BookDetails(
      book: (await _itemOf(row)) as LibraryBook,
      files: [
        for (final p in parts)
          BookFile(
            id: p.id,
            index: p.partIndex,
            relativePath: p.relativePath,
            durationMs: p.durationMs,
            sizeBytes: p.sizeBytes,
            link: _linkOf(p),
          ),
      ],
      chapters: [
        for (final c in chapters)
          BookChapter(
            id: c.id,
            index: c.chapterIndex,
            title: c.title,
            startMs: c.startMs,
            endMs: c.endMs,
          ),
      ],
    );
  }

  @override
  Future<List<LibraryItem>> listChildren(String? parentId) async =>
      _toItems(await _childrenQuery(parentId).get());

  @override
  Stream<List<LibraryItem>> watchChildren(String? parentId) =>
      _childrenQuery(parentId).watch().asyncMap(_toItems);

  @override
  Future<List<LibrarySearchHit>> searchLibrary(
    String query, {
    int offset = 0,
    int? limit,
  }) async => _searchHits(await _searchQuery(query, offset, limit).get());

  @override
  Stream<List<LibrarySearchHit>> watchSearch(
    String query, {
    int offset = 0,
    int? limit,
  }) => _searchQuery(query, offset, limit).watch().asyncMap(_searchHits);

  /// Items whose normalised title or author contains the normalised
  /// [query], everywhere in the tree, folders first, in one indexed-order
  /// SQL query with `LIMIT`/`OFFSET` (never the whole table in memory).
  /// `instr` is an exact substring test, so `%` and `_` need no escaping and
  /// non-Latin text matches itself exactly.
  Selectable<QueryRow> _searchQuery(String query, int offset, int? limit) {
    final needle = normalizeTitle(query);
    if (needle.isEmpty) {
      return _db.customSelect(
        'SELECT i.* FROM items i WHERE 0',
        readsFrom: {_db.items},
      );
    }
    return _db.customSelect(
      'SELECT i.* FROM items i '
      'WHERE instr(i.title_normalized, ?1) > 0 '
      "OR (i.kind = 'book' AND instr(i.author_normalized, ?1) > 0) "
      "ORDER BY i.kind = 'book', i.title_normalized, i.title, i.id "
      'LIMIT ?2 OFFSET ?3',
      variables: [
        Variable<String>(needle),
        Variable<int>(limit ?? -1),
        Variable<int>(offset),
      ],
      readsFrom: {_db.items},
    );
  }

  Future<List<LibrarySearchHit>> _searchHits(List<QueryRow> rows) async {
    final items = [for (final r in rows) _db.items.map(r.data)];
    final linked = await _linkedAmong([
      for (final i in items)
        if (i.kind == ItemKind.book) i.id,
    ]);
    final names = <String, ({String name, String? parent})>{};
    Future<List<String>> pathOf(String? parentId) async {
      final path = <String>[];
      var id = parentId;
      while (id != null && path.length <= 1000) {
        var folder = names[id];
        if (folder == null) {
          final row = await _db
              .customSelect(
                'SELECT title, parent_id FROM items WHERE id = ?',
                variables: [Variable.withString(id)],
                readsFrom: {_db.items},
              )
              .getSingleOrNull();
          if (row == null) break;
          folder = (
            name: row.read<String>('title'),
            parent: row.read<String?>('parent_id'),
          );
          names[id] = folder;
        }
        path.insert(0, folder.name);
        id = folder.parent;
      }
      return path;
    }

    return [
      for (final i in items)
        LibrarySearchHit(_toItem(i, linked), await pathOf(i.parentId)),
    ];
  }

  @override
  Future<List<LibraryItem>> listChildrenSorted(
    String? parentId,
    LibrarySort sort, {
    LibraryStatusFilter filter = LibraryStatusFilter.all,
    int offset = 0,
    int? limit,
  }) async => _sortedItems(
    await _sortedQuery(
      parentId,
      sort,
      filter: filter,
      offset: offset,
      limit: limit,
    ).get(),
    sort,
    offset: offset,
    limit: limit,
  );

  @override
  Stream<List<LibraryItem>> watchChildrenSorted(
    String? parentId,
    LibrarySort sort, {
    LibraryStatusFilter filter = LibraryStatusFilter.all,
    int offset = 0,
    int? limit,
  }) =>
      _sortedQuery(
        parentId,
        sort,
        filter: filter,
        offset: offset,
        limit: limit,
      ).watch().asyncMap(
        (rows) => _sortedItems(rows, sort, offset: offset, limit: limit),
      );

  /// The children of [parentId] ordered in SQL. Every order ends in the
  /// normalised title, the exact title and the id, so it is total.
  ///
  /// Author order cannot be done in SQL: SQLite lower-cases ASCII only and
  /// there is no normalised author column (a new column would need a schema
  /// version). It reads the whole level in title order and [_sortedItems]
  /// orders and slices it in Dart, which is correct for paging; it costs one
  /// pass over the level's rows (cheap at 5,000 books).
  Selectable<QueryRow> _sortedQuery(
    String? parentId,
    LibrarySort sort, {
    required LibraryStatusFilter filter,
    required int offset,
    required int? limit,
  }) {
    const tail = 'i.title_normalized, i.title, i.id';
    // Folders first in every mode but manual ('folder' < 'book').
    const foldersFirst = "i.kind = 'book'";
    final order = switch (sort) {
      LibrarySort.manual => 'i.sort_order, i.id',
      LibrarySort.title || LibrarySort.author => '$foldersFirst, $tail',
      LibrarySort.recentlyPlayed =>
        '$foldersFirst, p.last_played_at IS NULL, p.last_played_at DESC, '
            '$tail',
      LibrarySort.recentlyAdded => '$foldersFirst, i.added_at DESC, $tail',
    };
    final paged = sort != LibrarySort.author;
    return _db.customSelect(
      'SELECT i.* FROM items i '
      'LEFT JOIN progress p ON p.book_id = i.id '
      'WHERE i.parent_id IS ?1 ${_statusClause(filter)}'
      'ORDER BY $order'
      '${paged ? ' LIMIT ?2 OFFSET ?3' : ''}',
      variables: [
        Variable<String>(parentId),
        if (paged) Variable<int>(limit ?? -1),
        if (paged) Variable<int>(offset),
      ],
      readsFrom: {_db.items, _db.progress, _db.bookParts},
    );
  }

  /// The SQL condition keeping the books of [filter]'s status (and every
  /// folder), starting with `AND`; empty for all.
  static String _statusClause(LibraryStatusFilter filter) => switch (filter) {
    LibraryStatusFilter.all => '',
    LibraryStatusFilter.finished =>
      "AND (i.kind = 'folder' OR p.finished = 1) ",
    LibraryStatusFilter.inProgress =>
      "AND (i.kind = 'folder' OR "
          '(COALESCE(p.finished, 0) = 0 AND COALESCE(p.position_ms, 0) > 0)) ',
    LibraryStatusFilter.notStarted =>
      "AND (i.kind = 'folder' OR "
          '(COALESCE(p.finished, 0) = 0 AND COALESCE(p.position_ms, 0) = 0)) ',
  };

  Future<List<LibraryItem>> _sortedItems(
    List<QueryRow> rows,
    LibrarySort sort, {
    required int offset,
    required int? limit,
  }) async {
    final items = [for (final r in rows) _db.items.map(r.data)];
    if (sort != LibrarySort.author) return _toItems(items);
    String key(Item i) =>
        i.kind == ItemKind.book ? normalizeTitle(i.author ?? '') : '';
    int compare(Item a, Item b) {
      final folders = (a.kind == ItemKind.book ? 1 : 0).compareTo(
        b.kind == ItemKind.book ? 1 : 0,
      );
      if (folders != 0) return folders;
      final ka = key(a);
      final kb = key(b);
      // Books without an author sort after the ones with one.
      final blank = (ka.isEmpty ? 1 : 0).compareTo(kb.isEmpty ? 1 : 0);
      if (blank != 0) return blank;
      final byAuthor = ka.compareTo(kb);
      if (byAuthor != 0) return byAuthor;
      final byTitle = a.titleNormalized.compareTo(b.titleNormalized);
      if (byTitle != 0) return byTitle;
      final byExact = a.title.compareTo(b.title);
      return byExact != 0 ? byExact : a.id.compareTo(b.id);
    }

    items.sort(compare);
    final end = limit == null ? items.length : offset + limit;
    return _toItems(items.skip(offset).take(end - offset).toList());
  }

  @override
  Future<void> rename(String id, String title) => _db.transaction(() async {
    final row = await _requireRow(id);
    final valid = row.kind == ItemKind.folder
        ? _validFolderName(title)
        : _validTitle(title);
    if (row.kind == ItemKind.folder) {
      await _requireFreeFolderName(row.parentId, valid, except: {id});
    }
    await (_db.update(_db.items)..where((t) => t.id.equals(id))).write(
      ItemsCompanion(
        title: Value(valid),
        titleNormalized: Value(normalizeTitle(valid)),
      ),
    );
  });

  @override
  Future<void> move(String id, {String? newParentId, int? index}) =>
      moveAll([id], newParentId: newParentId, index: index);

  @override
  Future<LibraryMoveUndo> moveAll(
    List<String> ids, {
    String? newParentId,
    int? index,
  }) => _db.transaction(() => _moveAll(ids, newParentId, index));

  /// The body of [moveAll], inside the caller's transaction.
  Future<LibraryMoveUndo> _moveAll(
    List<String> ids,
    String? newParentId, [
    int? index,
  ]) async {
    final moving = ids.toSet().toList();
    final rows = [for (final id in moving) await _requireRow(id)];
    await _requireFolder(newParentId);
    // Cycle check: the destination and its ancestors must not include a moved
    // folder. One walk up from the destination covers every moved item.
    final folderIds = {
      for (final r in rows)
        if (r.kind == ItemKind.folder) r.id,
    };
    String? cursor = newParentId;
    while (cursor != null && folderIds.isNotEmpty) {
      if (folderIds.contains(cursor)) {
        throw LibraryException(
          LibraryErrorKind.cycle,
          'Folder $cursor cannot move into itself or a descendant.',
        );
      }
      cursor = (await _requireRow(cursor)).parentId;
    }
    final current = await _childrenQuery(newParentId).get();
    final movingSet = moving.toSet();
    final staying = [
      for (final r in current)
        if (!movingSet.contains(r.id)) r,
    ];
    // Name check: moved folders against the folders that stay and each other.
    final taken = {
      for (final r in staying)
        if (r.kind == ItemKind.folder) normalizeTitle(r.title),
    };
    for (final r in rows) {
      if (r.kind == ItemKind.folder && !taken.add(normalizeTitle(r.title))) {
        throw LibraryException(
          LibraryErrorKind.nameConflict,
          'A folder named "${r.title}" already exists there.',
        );
      }
    }
    final target = [for (final r in staying) r.id];
    target.insertAll(
      (index ?? target.length).clamp(0, target.length).toInt(),
      moving,
    );
    final currentIds = [for (final r in current) r.id];
    final unchanged =
        rows.every((r) => r.parentId == newParentId) &&
        _sameList(currentIds, target);
    final formerOrders = {newParentId: currentIds};
    for (final r in rows) {
      formerOrders[r.parentId] ??= await _childIds(r.parentId);
    }
    final undo = LibraryMoveUndo(
      formerParents: {for (final r in rows) r.id: r.parentId},
      formerOrders: formerOrders,
      movedInto: newParentId,
    );
    if (unchanged) return undo;
    final oldParents = <String?>{};
    for (final r in rows) {
      if (r.parentId == newParentId) continue;
      oldParents.add(r.parentId);
      await (_db.update(_db.items)..where((t) => t.id.equals(r.id))).write(
        ItemsCompanion(parentId: Value(newParentId)),
      );
    }
    await _step('parent-updated');
    await _writeOrder(newParentId, target);
    await _step('target-reordered');
    for (final parent in oldParents) {
      await _closeUp(parent);
    }
    return undo;
  }

  @override
  Future<({LibraryFolder folder, LibraryMoveUndo undo})> moveIntoNewFolder(
    List<String> ids, {
    required String title,
    bool numberTitle = false,
    String? parentId,
    String? at,
  }) => _db.transaction(() async {
    await _requireFolder(parentId);
    final before = await _childIds(parentId);
    final moving = ids.toSet();
    var place = at == null ? -1 : before.indexOf(at);
    if (place < 0) place = before.indexWhere(moving.contains);
    if (place < 0) place = before.length;
    final created = await _createFolder(
      numberTitle ? await _freeFolderName(parentId, title) : title,
      parentId,
    );
    final moved = await _moveAll(ids, created.id);
    // The folder takes the place among those that stay.
    final order = [
      for (final id in before)
        if (!moving.contains(id)) id,
    ];
    final index = before.take(place).where((id) => !moving.contains(id)).length;
    order.insert(index, created.id);
    await _writeOrder(parentId, order);
    await _step('folder-placed');
    return (
      folder: LibraryFolder(
        id: created.id,
        parentId: parentId,
        sortOrder: index,
        title: created.title,
        addedAt: created.addedAt,
      ),
      undo: LibraryMoveUndo(
        formerParents: moved.formerParents,
        formerOrders: {
          for (final MapEntry(:key, :value) in moved.formerOrders.entries)
            if (key != created.id) key: value,
          parentId: before,
        },
        movedInto: created.id,
        createdFolderId: created.id,
      ),
    );
  });

  @override
  Future<void> undoMove(LibraryMoveUndo undo) => _db.transaction(() async {
    final back = <String?, List<String>>{};
    for (final MapEntry(key: id, value: parent) in undo.formerParents.entries) {
      final row = await _row(id);
      if (row == null || row.parentId != undo.movedInto) {
        throw LibraryException(
          LibraryErrorKind.changedSince,
          'Item $id is no longer where the move put it.',
        );
      }
      (back[parent] ??= []).add(id);
    }
    for (final MapEntry(key: parent, value: ids) in back.entries) {
      await _moveAll(ids, parent);
    }
    final created = undo.createdFolderId;
    // Only when it is empty: deleting a folder takes its books along.
    if (created != null && (await _childIds(created)).isEmpty) {
      final row = await _requireRow(created);
      await (_db.delete(_db.items)..where((t) => t.id.equals(created))).go();
      await _closeUp(row.parentId);
      await _step('folder-removed');
    }
    for (final MapEntry(key: parent, value: former)
        in undo.formerOrders.entries) {
      final now = await _childIds(parent);
      final there = now.toSet();
      final known = former.toSet();
      await _writeOrder(parent, [
        for (final id in former)
          if (there.contains(id)) id,
        for (final id in now)
          if (!known.contains(id)) id,
      ]);
    }
    await _step('order-restored');
  });

  @override
  Future<String?> nextBookAfter(String bookId) =>
      _adjacentBook(bookId, forward: true);

  @override
  Future<String?> previousBookBefore(String bookId) =>
      _adjacentBook(bookId, forward: false);

  Future<String?> _adjacentBook(String bookId, {required bool forward}) async {
    final row = await _row(bookId);
    if (row == null || row.kind != ItemKind.book) return null;
    final books = [
      for (final r in await _childrenQuery(row.parentId).get())
        if (r.kind == ItemKind.book) r.id,
    ];
    final at = books.indexOf(bookId);
    final next = forward ? at + 1 : at - 1;
    return next >= 0 && next < books.length ? books[next] : null;
  }

  static bool _sameList(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  Future<void> reorder(String? parentId, List<String> orderedIds) =>
      _db.transaction(() async {
        final current = [
          for (final r in await _childrenQuery(parentId).get()) r.id,
        ];
        final sameSet =
            orderedIds.length == current.length &&
            orderedIds.toSet().length == orderedIds.length &&
            current.toSet().containsAll(orderedIds);
        if (!sameSet) {
          throw const LibraryException(
            LibraryErrorKind.invalidOrder,
            'Reorder must list every child of the folder exactly once.',
          );
        }
        await _writeOrder(parentId, orderedIds);
      });

  @override
  Future<void> delete(String id, {bool alsoDeleteText = false}) =>
      _db.transaction(() async {
        final row = await _requireRow(id);
        if (alsoDeleteText) {
          // Before the items go: the foreign key would only unlink the text.
          for (final bookId in await _bookIdsUnder(id)) {
            final textRow = await (_db.select(
              _db.companionTexts,
            )..where((t) => t.bookId.equals(bookId))).getSingleOrNull();
            await (_db.delete(
              _db.companionTexts,
            )..where((t) => t.bookId.equals(bookId))).go();
            // What other books had preserved for that text goes with it.
            if (textRow != null) await _db.dropPreservedOfText(textRow.id);
          }
        }
        final features = _features;
        if (features != null && features.hasDeleteHooks) {
          // Feature hooks run for every book that goes with the item (a folder
          // takes its books), inside this transaction and before the rows go.
          for (final bookId in await _bookIdsUnder(id)) {
            await features.runBookDeleted(_db, bookId);
          }
        }
        await (_db.delete(_db.items)..where((t) => t.id.equals(id))).go();
        // The remembered user edits of the books that went.
        await _db.customStatement(
          "DELETE FROM settings WHERE key LIKE 'book.%.edited' AND "
          'substr(key, 6, length(key) - 12) NOT IN (SELECT id FROM items)',
        );
        // The unbind memory of the bound books that went (see `LibraryBinder`).
        await _db.customStatement(
          "DELETE FROM settings WHERE key LIKE 'book.%.bound' AND "
          'substr(key, 6, length(key) - 11) NOT IN (SELECT id FROM items)',
        );
        // The answer about copies and the paths a removed copy left (see
        // `BookCopyKeeper`); the book's directory went as a whole.
        await _db.customStatement(
          "DELETE FROM settings WHERE key LIKE 'book.%.copies' AND "
          'substr(key, 6, length(key) - 12) NOT IN (SELECT id FROM items)',
        );
        await _db.customStatement(
          "DELETE FROM settings WHERE key LIKE 'book.%.removed' AND "
          'substr(key, 6, length(key) - 13) NOT IN (SELECT id FROM items)',
        );
        // The preserved-matches marker of the books that went (the rows went
        // through the foreign key cascade; see `preserved_book_data.dart`).
        await _db.customStatement(
          "DELETE FROM settings WHERE key LIKE 'companion.preserved.%' AND "
          'substr(key, 21) NOT IN (SELECT id FROM items)',
        );
        // The match details of the books that went (the rows went through
        // the foreign key cascade; see `match_store.dart`).
        await _db.customStatement(
          "DELETE FROM settings WHERE key LIKE 'companion.matches.%' AND "
          'substr(key, 19) NOT IN (SELECT id FROM items)',
        );
        await _step('item-deleted');
        await _closeUp(row.parentId);
      });

  @override
  Future<DeletionImpact> deletionImpact(String id) async {
    final row = await _row(id);
    if (row == null) return const DeletionImpact(exists: false);
    final bookIds = await _bookIdsUnder(id);
    final folders = await _db
        .customSelect(
          'WITH RECURSIVE tree(id) AS ('
          'SELECT id FROM items WHERE id = ?1 '
          'UNION ALL SELECT i.id FROM items i JOIN tree t '
          'ON i.parent_id = t.id) '
          'SELECT count(*) AS n FROM items JOIN tree USING (id) '
          'WHERE items.kind = ?2 AND items.id <> ?1',
          variables: [Variable.withString(id), Variable.withString('folder')],
        )
        .getSingle();
    return DeletionImpact(
      exists: true,
      bookIds: bookIds,
      folderCount: folders.read<int>('n'),
      linkedBookCount: (await _linkedAmong(bookIds)).length,
      textIds: await _textIdsOf(bookIds),
    );
  }

  Future<List<String>> _textIdsOf(List<String> bookIds) async {
    if (bookIds.isEmpty) return const [];
    final rows =
        await (_db.select(_db.companionTexts)
              ..where((t) => t.bookId.isIn(bookIds))
              ..orderBy([(t) => OrderingTerm.asc(t.id)]))
            .get();
    return [for (final r in rows) r.id];
  }

  @override
  Future<List<String>> claimGrantsForRelease(Iterable<String> candidates) =>
      _db.transaction(() async {
        final unreferenced = <String>[];
        for (final uri in candidates.toSet()) {
          final used = await _db
              .customSelect(
                'SELECT 1 FROM book_parts WHERE grant_uri = ?1 LIMIT 1',
                variables: [Variable.withString(uri)],
                readsFrom: {_db.bookParts},
              )
              .get();
          if (used.isNotEmpty) continue;
          unreferenced.add(uri);
          // A tree grant is a `/tree/...` URI with no `/document/` part.
          final isTree = uri.contains('/tree/') && !uri.contains('/document/');
          await _db.customInsert(
            'INSERT OR IGNORE INTO linked_grants (uri, kind, taken_at) '
            'VALUES (?1, ?2, ?3)',
            variables: [
              Variable.withString(uri),
              Variable.withString(isTree ? 'tree' : 'document'),
              Variable.withInt(DateTime.now().millisecondsSinceEpoch),
            ],
            updates: {_db.linkedGrants},
          );
        }
        return unreferenced;
      });

  @override
  Future<List<String>> pendingGrantReleases() async {
    final rows = await _db
        .customSelect(
          'SELECT uri FROM linked_grants WHERE uri NOT IN '
          '(SELECT grant_uri FROM book_parts WHERE grant_uri IS NOT NULL) '
          'ORDER BY uri',
          readsFrom: {_db.linkedGrants, _db.bookParts},
        )
        .get();
    return [for (final r in rows) r.read<String>('uri')];
  }

  @override
  Future<void> forgetGrants(Iterable<String> uris) async {
    for (final uri in uris) {
      await (_db.delete(
        _db.linkedGrants,
      )..where((t) => t.uri.equals(uri))).go();
    }
  }

  // -- helpers --------------------------------------------------------------

  /// Ids of the books at or below [id].
  Future<List<String>> _bookIdsUnder(String id) async {
    final rows = await _db
        .customSelect(
          'WITH RECURSIVE tree(id) AS ('
          'SELECT id FROM items WHERE id = ?1 '
          'UNION ALL SELECT i.id FROM items i JOIN tree t '
          'ON i.parent_id = t.id) '
          'SELECT items.id AS id FROM items JOIN tree USING (id) '
          'WHERE items.kind = ?2 ORDER BY items.id',
          variables: [Variable.withString(id), Variable.withString('book')],
        )
        .get();
    return [for (final r in rows) r.read<String>('id')];
  }

  String _validTitle(String title) {
    final trimmed = title.trim();
    if (trimmed.isEmpty) {
      throw const LibraryException(
        LibraryErrorKind.invalidTitle,
        'A title cannot be empty.',
      );
    }
    return trimmed;
  }

  String _validFolderName(String title) {
    final valid = _validTitle(title);
    if (valid.runes.length > maxFolderNameLength) {
      throw const LibraryException(
        LibraryErrorKind.nameTooLong,
        'A folder name can have at most $maxFolderNameLength characters.',
      );
    }
    return valid;
  }

  /// Throws `nameConflict` when a folder under [parentId] other than those in
  /// [except] has the same normalised name as [name]. Books do not count:
  /// two editions of a book may share a title.
  Future<void> _requireFreeFolderName(
    String? parentId,
    String name, {
    Set<String> except = const {},
  }) async {
    final wanted = normalizeTitle(name);
    for (final r in await _childrenQuery(parentId).get()) {
      if (r.kind == ItemKind.folder &&
          !except.contains(r.id) &&
          normalizeTitle(r.title) == wanted) {
        throw LibraryException(
          LibraryErrorKind.nameConflict,
          'A folder named "$name" already exists here.',
        );
      }
    }
  }

  /// [name], or with the first number from 2 that no folder under [parentId]
  /// has.
  Future<String> _freeFolderName(String? parentId, String name) async {
    final taken = {
      for (final r in await _childrenQuery(parentId).get())
        if (r.kind == ItemKind.folder) normalizeTitle(r.title),
    };
    var free = name;
    for (var n = 2; taken.contains(normalizeTitle(free)); n++) {
      free = '$name $n';
    }
    return free;
  }

  Future<Item?> _row(String id) =>
      (_db.select(_db.items)..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<Item> _requireRow(String id) async =>
      await _row(id) ??
      (throw LibraryException(
        LibraryErrorKind.notFound,
        'No library item with id $id.',
      ));

  /// Throws unless [id] is null (the root) or an existing folder.
  Future<void> _requireFolder(String? id) async {
    if (id == null) return;
    final row = await _requireRow(id);
    if (row.kind != ItemKind.folder) {
      throw LibraryException(
        LibraryErrorKind.notAFolder,
        'Item $id is a book, not a folder.',
      );
    }
  }

  SimpleSelectStatement<$ItemsTable, Item> _childrenQuery(String? parentId) =>
      _db.select(_db.items)
        ..where(
          (t) => parentId == null
              ? t.parentId.isNull()
              : t.parentId.equals(parentId),
        )
        ..orderBy([
          (t) => OrderingTerm.asc(t.sortOrder),
          (t) => OrderingTerm.asc(t.id),
        ]);

  Future<List<String>> _childIds(String? parentId) async => [
    for (final r in await _childrenQuery(parentId).get()) r.id,
  ];

  Future<int> _childCount(String? parentId) async {
    final count = _db.items.id.count();
    final query = _db.selectOnly(_db.items)
      ..addColumns([count])
      ..where(
        parentId == null
            ? _db.items.parentId.isNull()
            : _db.items.parentId.equals(parentId),
      );
    return (await query.getSingle()).read(count) ?? 0;
  }

  /// Rewrites sibling positions to 0..n-1 following [orderedIds], touching
  /// only rows whose position changes.
  Future<void> _writeOrder(String? parentId, List<String> orderedIds) async {
    final existing = {
      for (final r in await _childrenQuery(parentId).get()) r.id: r.sortOrder,
    };
    for (var i = 0; i < orderedIds.length; i++) {
      final id = orderedIds[i];
      if (existing[id] == i) continue;
      await (_db.update(_db.items)..where((t) => t.id.equals(id))).write(
        ItemsCompanion(sortOrder: Value(i)),
      );
    }
  }

  /// Closes the gap left in [parentId] by a removed or moved-out child.
  Future<void> _closeUp(String? parentId) async => _writeOrder(parentId, [
    for (final r in await _childrenQuery(parentId).get()) r.id,
  ]);

  /// Records in `linked_grants` the grant of every linked file in [files]
  /// (design L4): `document` when the grant is the document's own, `tree`
  /// when it covers a folder. A grant already recorded keeps its row.
  Future<void> _recordGrants(List<NewBookFile> files) async {
    for (final link in [for (final f in files) ?f.link]) {
      await _db
          .into(_db.linkedGrants)
          .insert(
            LinkedGrantsCompanion.insert(
              uri: link.grantUri,
              kind: link.grantUri == link.documentUri ? 'document' : 'tree',
              takenAt: _now().millisecondsSinceEpoch,
            ),
            mode: InsertMode.insertOrIgnore,
          );
    }
  }

  @override
  Future<void> relinkParts(
    String bookId,
    Map<int, ({LinkedLocation link, int sizeBytes})> links,
  ) => _db.transaction(() async {
    final row = await _requireRow(bookId);
    if (row.kind != ItemKind.book) {
      throw LibraryException(
        LibraryErrorKind.notFound,
        'Item $bookId is a folder, not a book.',
      );
    }
    for (final entry in links.entries) {
      final updated =
          await (_db.update(_db.bookParts)..where(
                (t) => t.bookId.equals(bookId) & t.partIndex.equals(entry.key),
              ))
              .write(
                BookPartsCompanion(
                  documentUri: Value(entry.value.link.documentUri),
                  grantUri: Value(entry.value.link.grantUri),
                  displayName: Value(entry.value.link.displayName),
                  modifiedAtMs: Value(
                    entry.value.link.modifiedAt.millisecondsSinceEpoch,
                  ),
                  sizeBytes: Value(entry.value.sizeBytes),
                ),
              );
      if (updated == 0) {
        throw LibraryException(
          LibraryErrorKind.notFound,
          'Book $bookId has no part ${entry.key}.',
        );
      }
    }
    await _recordGrants([
      for (final e in links.values)
        NewBookFile(relativePath: 'x', link: e.link),
    ]);
  });

  @override
  Future<Set<String>> referencedGrantUris() async {
    final rows = await _db
        .customSelect(
          'SELECT DISTINCT grant_uri FROM book_parts '
          'WHERE grant_uri IS NOT NULL',
          readsFrom: {_db.bookParts},
        )
        .get();
    return {for (final r in rows) r.read<String>('grant_uri')};
  }

  /// Ids among [bookIds] that have at least one linked part.
  Future<Set<String>> _linkedAmong(List<String> bookIds) async {
    if (bookIds.isEmpty) return const {};
    final found = <String>{};
    // Stay under SQLite's variable limit on large levels.
    for (var start = 0; start < bookIds.length; start += 500) {
      final chunk = bookIds.sublist(
        start,
        start + 500 > bookIds.length ? bookIds.length : start + 500,
      );
      final marks = List.filled(chunk.length, '?').join(', ');
      final rows = await _db
          .customSelect(
            'SELECT DISTINCT book_id FROM book_parts WHERE document_uri IS '
            'NOT NULL AND book_id IN ($marks)',
            variables: [for (final id in chunk) Variable<String>(id)],
            readsFrom: {_db.bookParts},
          )
          .get();
      found.addAll(rows.map((r) => r.read<String>('book_id')));
    }
    return found;
  }

  Future<List<LibraryItem>> _toItems(List<Item> rows) async {
    final linked = await _linkedAmong([
      for (final r in rows)
        if (r.kind == ItemKind.book) r.id,
    ]);
    return [for (final row in rows) _toItem(row, linked)];
  }

  Future<LibraryItem> _itemOf(Item row) async =>
      _toItem(row, await _linkedAmong([row.id]));

  LinkedLocation? _linkOf(BookPart p) {
    final uri = p.documentUri;
    if (uri == null) return null;
    return LinkedLocation(
      documentUri: uri,
      grantUri: p.grantUri ?? uri,
      displayName: p.displayName ?? p.relativePath,
      modifiedAt: DateTime.fromMillisecondsSinceEpoch(p.modifiedAtMs ?? 0),
    );
  }

  LibraryItem _toItem(Item row, Set<String> linked) => switch (row.kind) {
    ItemKind.folder => LibraryFolder(
      id: row.id,
      parentId: row.parentId,
      sortOrder: row.sortOrder,
      title: row.title,
      addedAt: row.addedAt,
    ),
    ItemKind.book => LibraryBook(
      id: row.id,
      parentId: row.parentId,
      sortOrder: row.sortOrder,
      title: row.title,
      addedAt: row.addedAt,
      author: row.author,
      coverPath: row.coverPath,
      sourceId: row.sourceId,
      sourceUrl: row.sourceUrl,
      contentHash: row.contentHash,
      isLinked: linked.contains(row.id),
    ),
  };

  static String _editedKey(String bookId) => 'book.$bookId.edited';

  Future<Set<MissingDetail>> _readEdited(String bookId) async {
    final row = await _db
        .customSelect(
          'SELECT value FROM settings WHERE key = ?',
          variables: [Variable.withString(_editedKey(bookId))],
          readsFrom: {_db.settings},
        )
        .getSingleOrNull();
    final text = row?.read<String>('value') ?? '';
    return {
      for (final d in const [MissingDetail.author, MissingDetail.cover])
        if (text.split(',').contains(d.name)) d,
    };
  }

  @override
  Future<Set<MissingDetail>> editedByUser(String bookId) async => {
    ...await _readEdited(bookId),
    for (final d in (await readBookDetailRows(_db, bookId)).values)
      if (d.source.origin == DetailOrigin.user) d.field,
  };

  @override
  Stream<BookMetadata?> watchMetadata(String bookId) => _db
      // Drift tells live queries apart by their text alone, not by the tables
      // they read: each one needs its own (test/library/live_queries_test.dart).
      .customSelect(
        "SELECT 'book details'",
        readsFrom: {_db.items, _db.bookDetailRows},
      )
      .watch()
      .asyncMap((_) => getMetadata(bookId));

  @override
  Future<BookMetadata?> getMetadata(String bookId) => _db.transaction(() async {
    final row = await _row(bookId);
    if (row == null || row.kind != ItemKind.book) return null;
    final edited = await _readEdited(bookId);
    final stored = await readBookDetailRows(_db, bookId);

    // Author and cover live in `items`. Their row only names the source,
    // and only while it still has the value that is there.
    BookDetail<String> item(MissingDetail field, String? value) {
      final known = value == null || value.trim().isEmpty ? null : value;
      if (edited.contains(field)) {
        return BookDetail(known, const DetailSource.user());
      }
      final origin = stored[field];
      return BookDetail(
        known,
        known != null && origin?.text == known ? origin!.source : null,
      );
    }

    BookDetail<T> detail<T extends Object>(MissingDetail field) {
      final d = stored[field];
      final text = d?.text;
      if (d == null) return BookDetail<T>.unknown();
      if (text == null) return BookDetail<T>(null, d.source);
      final value = decodeDetail(field, text);
      return value is T
          ? BookDetail<T>(value, d.source)
          : BookDetail<T>.unknown();
    }

    return BookMetadata(
      author: item(MissingDetail.author, row.author),
      cover: item(MissingDetail.cover, row.coverPath),
      narrators: detail(MissingDetail.narrators),
      series: detail(MissingDetail.series),
      description: detail(MissingDetail.description),
      publisher: detail(MissingDetail.publisher),
      releaseDate: detail(MissingDetail.releaseDate),
      language: detail(MissingDetail.language),
      isbn: detail(MissingDetail.isbn),
    );
  });

  /// The user's [changes] as rows. Throws before anything is written.
  static List<StoredBookDetail> _userDetails(
    Map<MissingDetail, FieldChange<Object?>?> changes,
  ) => [
    for (final MapEntry(key: field, value: change) in changes.entries)
      if (change != null)
        switch (encodeDetail(field, change.value, lenient: false)) {
          (text: _, problem: DetailProblem.tooLong) => throw LibraryException(
            LibraryErrorKind.nameTooLong,
            'The ${field.name} is too long.',
          ),
          (text: _, problem: DetailProblem.invalid) => throw LibraryException(
            LibraryErrorKind.invalidDetail,
            'The ${field.name} is not valid.',
          ),
          (:final text, problem: null) => StoredBookDetail(
            field,
            text,
            const DetailSource.user(),
          ),
        },
  ];

  @override
  Future<LibraryBook> updateBookDetails(
    String bookId, {
    String? title,
    FieldChange<String?>? author,
    FieldChange<String?>? coverPath,
    FieldChange<List<String>?>? narrators,
    FieldChange<BookSeries?>? series,
    FieldChange<String?>? description,
    FieldChange<String?>? publisher,
    FieldChange<String?>? releaseDate,
    FieldChange<String?>? language,
    FieldChange<String?>? isbn,
  }) => _db.transaction(() async {
    final row = await _requireRow(bookId);
    if (row.kind != ItemKind.book) {
      throw LibraryException(
        LibraryErrorKind.notFound,
        'Item $bookId is a folder, not a book.',
      );
    }
    final newTitle = title == null ? null : _validTitle(title);
    if (newTitle != null && newTitle.runes.length > maxBookTitleLength) {
      throw const LibraryException(
        LibraryErrorKind.nameTooLong,
        'A title can have at most $maxBookTitleLength characters.',
      );
    }
    String? newAuthor;
    if (author != null) {
      final trimmed = author.value?.trim();
      newAuthor = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
      if (newAuthor != null && newAuthor.runes.length > maxAuthorLength) {
        throw const LibraryException(
          LibraryErrorKind.nameTooLong,
          'An author can have at most $maxAuthorLength characters.',
        );
      }
    }
    final cover = coverPath == null || coverPath.value == null
        ? null
        : RelativePath.parse(coverPath.value!).value;
    final details = _userDetails({
      MissingDetail.narrators: narrators,
      MissingDetail.series: series,
      MissingDetail.description: description,
      MissingDetail.publisher: publisher,
      MissingDetail.releaseDate: releaseDate,
      MissingDetail.language: language,
      MissingDetail.isbn: isbn,
    });
    await (_db.update(_db.items)..where((t) => t.id.equals(bookId))).write(
      ItemsCompanion(
        title: newTitle == null ? const Value.absent() : Value(newTitle),
        titleNormalized: newTitle == null
            ? const Value.absent()
            : Value(normalizeTitle(newTitle)),
        author: author == null ? const Value.absent() : Value(newAuthor),
        authorNormalized: author == null
            ? const Value.absent()
            : Value(normalizeTitle(newAuthor ?? '')),
        coverPath: coverPath == null ? const Value.absent() : Value(cover),
      ),
    );
    if (author != null || coverPath != null) {
      final edited = await _readEdited(bookId)
        ..addAll([
          if (author != null) MissingDetail.author,
          if (coverPath != null) MissingDetail.cover,
        ]);
      await _db.customStatement(
        'INSERT OR REPLACE INTO settings (key, value) VALUES (?, ?)',
        [_editedKey(bookId), edited.map((d) => d.name).join(',')],
      );
      if (author != null) {
        await deleteBookDetailRow(_db, bookId, MissingDetail.author);
      }
      if (coverPath != null) {
        await deleteBookDetailRow(_db, bookId, MissingDetail.cover);
      }
    }
    for (final detail in details) {
      await writeBookDetailRow(_db, bookId, detail);
    }
    await _step('book-edited');
    return (await _itemOf(await _requireRow(bookId))) as LibraryBook;
  });

  @override
  Future<Set<MissingDetail>> fillMissingDetails(
    String bookId, {
    String? author,
    String? coverPath,
    BookDetailValues? details,
    DetailSource? source,
    Set<MissingDetail> replacingPlugins = const {},
  }) async {
    if (source?.origin == DetailOrigin.user) {
      throw ArgumentError('An edit of the user goes to updateBookDetails.');
    }
    if (details != null && source == null) {
      throw ArgumentError('Details need the source they are from.');
    }
    return _db.transaction(() async {
      final filled = <MissingDetail>{};
      // A field the user edited or removed is theirs: never filled again.
      final edited = await _readEdited(bookId);
      final name = edited.contains(MissingDetail.author)
          ? null
          : author?.trim();
      if (name != null && name.isNotEmpty) {
        final n = await _db.customUpdate(
          'UPDATE items SET author = ?, author_normalized = ? WHERE id = ? '
          "AND kind = 'book' AND (author IS NULL OR TRIM(author) = '')",
          variables: [
            Variable.withString(name),
            Variable.withString(normalizeTitle(name)),
            Variable.withString(bookId),
          ],
          updates: {_db.items},
        );
        if (n > 0) {
          filled.add(MissingDetail.author);
          await _rememberSource(bookId, MissingDetail.author, name, source);
        }
      }
      if (coverPath != null && !edited.contains(MissingDetail.cover)) {
        final path = RelativePath.parse(coverPath).value;
        final n = await _db.customUpdate(
          "UPDATE items SET cover_path = ? WHERE id = ? AND kind = 'book' "
          'AND cover_path IS NULL',
          variables: [Variable.withString(path), Variable.withString(bookId)],
          updates: {_db.items},
        );
        if (n > 0) {
          filled.add(MissingDetail.cover);
          await _rememberSource(bookId, MissingDetail.cover, path, source);
        }
      }
      if (details != null && source != null) {
        filled.addAll(
          await _fillDetails(bookId, details, source, replacingPlugins),
        );
      }
      return filled;
    });
  }

  /// Remembers where the author or cover [value] just written came from.
  Future<void> _rememberSource(
    String bookId,
    MissingDetail field,
    String value,
    DetailSource? source,
  ) => source == null
      ? deleteBookDetailRow(_db, bookId, field)
      : writeBookDetailRow(_db, bookId, StoredBookDetail(field, value, source));

  Future<Set<MissingDetail>> _fillDetails(
    String bookId,
    BookDetailValues details,
    DetailSource source,
    Set<MissingDetail> replacingPlugins,
  ) async {
    if ((await _row(bookId))?.kind != ItemKind.book) return const {};
    final stored = await readBookDetailRows(_db, bookId);
    for (final field in details.byField.keys) {
      if (replacingPlugins.contains(field) &&
          stored[field]?.source.origin == DetailOrigin.plugin) {
        await deleteBookDetailRow(_db, bookId, field);
        stored.remove(field);
      }
    }
    final filled = <MissingDetail>{};
    for (final MapEntry(key: field, :value) in details.byField.entries) {
      final there = stored[field]?.source.origin;
      final open =
          there == null ||
          (there == DetailOrigin.plugin && source.origin == DetailOrigin.file);
      if (!open) continue;
      final text = encodeDetail(field, value, lenient: true).text;
      if (text == null) continue;
      await writeBookDetailRow(
        _db,
        bookId,
        StoredBookDetail(field, text, source),
      );
      filled.add(field);
    }
    return filled;
  }

  @override
  Future<int> countBooksWithPluginDetails(String pluginId) async {
    final row = await _db
        .customSelect(
          'SELECT COUNT(DISTINCT book_id) AS books FROM book_details '
          "WHERE origin = 'plugin' AND plugin_id = ? AND value IS NOT NULL",
          variables: [Variable.withString(pluginId)],
        )
        .getSingle();
    return row.read<int>('books');
  }

  @override
  Future<List<String>> removePluginDetails(String pluginId) =>
      _db.transaction(() async {
        final rows =
            await (_db.select(_db.bookDetailRows)..where(
                  (t) =>
                      t.pluginId.equals(pluginId) &
                      t.field.isIn([
                        MissingDetail.author.name,
                        MissingDetail.cover.name,
                      ]),
                ))
                .get();
        final covers = <String>{};
        for (final row in rows) {
          final value = row.value;
          if (value == null) continue;
          // Only the value the plugin gave; it may have changed since.
          final isAuthor = row.field == MissingDetail.author.name;
          final n = await _db.customUpdate(
            isAuthor
                ? "UPDATE items SET author = NULL, author_normalized = '' "
                      'WHERE id = ? AND author = ?'
                : 'UPDATE items SET cover_path = NULL '
                      'WHERE id = ? AND cover_path = ?',
            variables: [
              Variable.withString(row.bookId),
              Variable.withString(value),
            ],
            updates: {_db.items},
          );
          if (n > 0 && !isAuthor) covers.add(value);
        }
        await (_db.delete(
          _db.bookDetailRows,
        )..where((t) => t.pluginId.equals(pluginId))).go();
        await _step('plugin-details-removed');
        final unused = <String>[];
        for (final path in covers) {
          final user =
              await (_db.select(_db.items)
                    ..where((t) => t.coverPath.equals(path))
                    ..limit(1))
                  .getSingleOrNull();
          if (user == null) unused.add(path);
        }
        return unused;
      });
}
