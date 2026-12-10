/// [BookmarkStore] on the `playback_bookmarks` table.
library;

import 'dart:async';

import 'package:drift/drift.dart';

import '../../library/db/library_database.dart';
import '../bookmark.dart';
import '../bookmark_store.dart';

/// Name of the bookmarks table (created by the `playback` feature, version 2).
const String bookmarksTable = 'playback_bookmarks';

const _columns = 'id, book_id, position_ms, created_at, note, kind';

/// Keeps bookmarks in `playback_bookmarks`; open the library database with
/// `playbackLibraryFeature` registered first. Deleting a book removes its
/// rows through the table's foreign key.
final class DriftBookmarkStore implements BookmarkStore {
  /// Creates the store on [db].
  const DriftBookmarkStore(this.db);

  /// The library database.
  final LibraryDatabase db;

  Bookmark _read(QueryRow r) => Bookmark(
    id: r.read<int>('id'),
    bookId: r.read<String>('book_id'),
    positionMs: r.read<int>('position_ms'),
    createdAt: DateTime.fromMillisecondsSinceEpoch(
      r.read<int>('created_at'),
      isUtc: true,
    ),
    note: r.readNullable<String>('note'),
    kind: r.read<String>('kind') == 'manual'
        ? BookmarkKind.manual
        : BookmarkKind.automatic,
  );

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on BookmarkException {
      rethrow;
    } on Exception catch (e) {
      throw BookmarkException(BookmarkFailure.storageFailed, '$e');
    }
  }

  void _changed(UpdateKind kind) =>
      db.notifyUpdates({TableUpdate(bookmarksTable, kind: kind)});

  Future<bool> _bookExists(String bookId) async =>
      (await db
              .customSelect(
                'SELECT 1 FROM items WHERE id = ?',
                variables: [Variable.withString(bookId)],
              )
              .get())
          .isNotEmpty;

  Future<List<Bookmark>> _select(
    String where,
    List<Variable> variables, {
    String order = 'position_ms, id',
    String limit = '',
  }) async => [
    for (final r
        in await db
            .customSelect(
              'SELECT $_columns FROM $bookmarksTable WHERE $where '
              'ORDER BY $order$limit',
              variables: variables,
            )
            .get())
      _read(r),
  ];

  Future<int> _insertRow(Bookmark b, {required bool withId}) async {
    try {
      final id = await db.customInsert(
        'INSERT INTO $bookmarksTable '
        '(${withId ? 'id, ' : ''}book_id, position_ms, created_at, note, kind) '
        'VALUES (${withId ? '?, ' : ''}?, ?, ?, ?, ?)',
        variables: [
          if (withId) Variable.withInt(b.id),
          Variable.withString(b.bookId),
          Variable.withInt(b.positionMs),
          Variable.withInt(b.createdAt.millisecondsSinceEpoch),
          Variable<String>(b.note),
          Variable.withString(b.kind.name),
        ],
      );
      _changed(UpdateKind.insert);
      return id;
    } on Exception catch (e) {
      if (!await _bookExists(b.bookId)) {
        throw BookmarkException(
          BookmarkFailure.unknownBook,
          'No book ${b.bookId}',
        );
      }
      if (withId && await get(b.id) != null) {
        throw BookmarkException(
          BookmarkFailure.idTaken,
          'Bookmark ${b.id} exists',
        );
      }
      throw BookmarkException(BookmarkFailure.storageFailed, '$e');
    }
  }

  @override
  Future<Bookmark> insert({
    required String bookId,
    required int positionMs,
    required DateTime createdAt,
    required BookmarkKind kind,
    String? note,
  }) => _guard(() async {
    final row = Bookmark(
      id: 0,
      bookId: bookId,
      positionMs: positionMs,
      createdAt: createdAt,
      kind: kind,
      note: note,
    );
    final id = await _insertRow(row, withId: false);
    return Bookmark(
      id: id,
      bookId: bookId,
      positionMs: positionMs,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        createdAt.millisecondsSinceEpoch,
        isUtc: true,
      ),
      kind: kind,
      note: note,
    );
  });

  @override
  Future<void> restore(Bookmark bookmark) =>
      _guard(() => _insertRow(bookmark, withId: true));

  @override
  Future<Bookmark?> get(int id) => _guard(() async {
    final rows = await _select('id = ?', [Variable.withInt(id)]);
    return rows.isEmpty ? null : rows.first;
  });

  @override
  Future<Bookmark?> update(
    int id, {
    required String? note,
    required BookmarkKind kind,
  }) => _guard(() async {
    final changed = await db.customUpdate(
      'UPDATE $bookmarksTable SET note = ?, kind = ? WHERE id = ?',
      variables: [
        Variable<String>(note),
        Variable.withString(kind.name),
        Variable.withInt(id),
      ],
    );
    if (changed == 0) return null;
    _changed(UpdateKind.update);
    return get(id);
  });

  @override
  Future<bool> delete(int id) => _guard(() async {
    final changed = await db.customUpdate(
      'DELETE FROM $bookmarksTable WHERE id = ?',
      variables: [Variable.withInt(id)],
    );
    if (changed > 0) _changed(UpdateKind.delete);
    return changed > 0;
  });

  @override
  Future<List<Bookmark>> list(String bookId) =>
      _guard(() => _select('book_id = ?', [Variable.withString(bookId)]));

  @override
  Stream<List<Bookmark>> watch(String bookId) {
    late StreamController<List<Bookmark>> controller;
    StreamSubscription<Set<TableUpdate>>? updates;
    List<Bookmark>? last;
    var queue = Future<void>.value();

    void refresh() {
      queue = queue.then((_) async {
        if (controller.isClosed) return;
        try {
          final now = await list(bookId);
          if (controller.isClosed) return;
          final previous = last;
          if (previous == null || !_same(previous, now)) {
            last = now;
            controller.add(now);
          }
        } on BookmarkException catch (e, s) {
          if (!controller.isClosed) controller.addError(e, s);
        }
      });
    }

    controller = StreamController<List<Bookmark>>(
      onListen: () {
        // Deleting a book cascades without a notice for this table, so the
        // items table is watched too.
        updates = db
            .tableUpdates(
              const TableUpdateQuery.allOf([
                TableUpdateQuery.onTableName(bookmarksTable),
                TableUpdateQuery.onTableName('items'),
              ]),
            )
            .listen((_) => refresh());
        refresh();
      },
      onCancel: () async {
        await updates?.cancel();
        unawaited(controller.close());
      },
    );
    return controller.stream;
  }

  @override
  Future<int> count(String bookId, {BookmarkKind? kind}) => _guard(() async {
    final rows = await db
        .customSelect(
          'SELECT COUNT(*) AS n FROM $bookmarksTable WHERE book_id = ?'
          '${kind == null ? '' : ' AND kind = ?'}',
          variables: [
            Variable.withString(bookId),
            if (kind != null) Variable.withString(kind.name),
          ],
        )
        .get();
    return rows.first.read<int>('n');
  });

  @override
  Future<List<Bookmark>> inRange(String bookId, int fromMs, int toMs) => _guard(
    () => _select('book_id = ? AND position_ms >= ? AND position_ms < ?', [
      Variable.withString(bookId),
      Variable.withInt(fromMs),
      Variable.withInt(toMs),
    ]),
  );

  @override
  Future<List<Bookmark>> oldestAutomatic(String bookId, {required int limit}) =>
      _guard(
        () => _select(
          'book_id = ? AND kind = ?',
          [Variable.withString(bookId), Variable.withString('automatic')],
          order: 'created_at, id',
          limit: ' LIMIT $limit',
        ),
      );
}

bool _same(List<Bookmark> a, List<Bookmark> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
