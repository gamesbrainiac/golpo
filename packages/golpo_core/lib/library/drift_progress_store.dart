/// Drift implementation of [ProgressStore].
library;

import 'dart:async';

import 'package:drift/drift.dart';

import '../src/summaries/played_audio.dart';
import 'db/library_database.dart';
import 'db/played_rows.dart';
import 'db/tables.dart';
import 'library_repository.dart';
import 'models.dart';
import 'progress_store.dart';

/// Starts a one-shot timer. Tests pass a fake so nothing sleeps.
typedef TimerFactory = Timer Function(Duration delay, void Function() action);

/// How long a position update may wait before it is written.
const Duration defaultProgressWriteInterval = Duration(seconds: 2);

/// [ProgressStore] on a [LibraryDatabase].
///
/// Position updates arrive several times a second, so [setPosition] keeps only
/// the latest value per book in memory and writes it once per [interval]. The
/// timer starts at the first update after a write and is not restarted by
/// later updates, so a steady stream still writes every [interval] (a classic
/// trailing debounce would starve). Writes of an unchanged value are skipped.
///
/// Played audio waits and is written with the position, in one transaction.
///
/// Durability trade-off: if the process dies before the timer fires or
/// [flush] runs, the position written last survives and at most [interval]
/// (default 2 s) of listening progress is lost. Callers flush on pause, book
/// switch and app backgrounding, which are the moments a kill is likely. A
/// failed background write keeps the value pending and is retried at the next
/// update or flush.
class DriftProgressStore implements ProgressStore {
  /// Creates a store over [db]. [clock] defaults to `DateTime.now`, [timers]
  /// to [Timer.new].
  DriftProgressStore(
    this._db, {
    this.interval = defaultProgressWriteInterval,
    DateTime Function()? clock,
    TimerFactory? timers,
  }) : _now = clock ?? DateTime.now,
       _startTimer = timers ?? Timer.new;

  /// The coalescing window for position writes.
  final Duration interval;

  final LibraryDatabase _db;
  final DateTime Function() _now;
  final TimerFactory _startTimer;

  final Map<String, int> _pending = {};
  final Map<String, List<PlayedSpan>> _pendingPlayed = {};
  Timer? _timer;
  Future<void> _writes = Future.value();

  /// The clock reading cut to whole seconds, the precision Drift stores.
  DateTime _timestamp() {
    final ms = _now().millisecondsSinceEpoch;
    return DateTime.fromMillisecondsSinceEpoch(ms - ms % 1000);
  }

  @override
  Future<BookProgress?> getProgress(String bookId) async {
    final stored = await _read(bookId);
    if (stored == null) return null;
    final duration = await _duration(bookId);
    final position = _clamp(_pending[bookId] ?? stored.positionMs, duration);
    return position == stored.positionMs
        ? stored
        : _withPosition(stored, position);
  }

  @override
  Stream<BookProgress?> watchProgress(String bookId) =>
      _query(bookId)
          .watch()
          .map((rows) => rows.isEmpty ? null : _toProgress(rows.first));

  @override
  Future<void> setPosition(
    String bookId,
    int positionMs, {
    List<PlayedSpan> played = const [],
  }) async {
    _pending[bookId] = positionMs < 0 ? 0 : positionMs;
    _addPendingPlayed(bookId, played);
    _timer ??= _startTimer(interval, () {
      _timer = null;
      // A failure keeps the value pending; the next update or flush retries.
      unawaited(flush().then((_) {}, onError: (Object _) {}));
    });
  }

  void _addPendingPlayed(String bookId, List<PlayedSpan> played) {
    if (played.isEmpty) return;
    _pendingPlayed[bookId] = joinPlayed([
      ...?_pendingPlayed[bookId],
      ...played,
    ]);
  }

  @override
  Future<void> flush() {
    _timer?.cancel();
    _timer = null;
    final next = _writes.then((_) => _writePending());
    // Keep the chain alive after a failure so later flushes still run.
    _writes = next.then((_) {}, onError: (Object _) {});
    return next;
  }

  Future<void> _writePending() async {
    final batch = Map<String, int>.of(_pending);
    final played = Map<String, List<PlayedSpan>>.of(_pendingPlayed);
    _pending.clear();
    _pendingPlayed.clear();
    try {
      for (final entry in batch.entries) {
        await _writePosition(
          entry.key,
          entry.value,
          played[entry.key] ?? const [],
        );
      }
    } catch (_) {
      // Put back what was not superseded by a newer update.
      for (final entry in batch.entries) {
        _pending.putIfAbsent(entry.key, () => entry.value);
      }
      played.forEach(_addPendingPlayed);
      rethrow;
    }
  }

  Future<void> _writePosition(
    String bookId,
    int requested,
    List<PlayedSpan> played,
  ) => _db.transaction(() async {
    if (!await _bookExists(bookId)) return; // Deleted while playing.
    await addPlayedRows(_db, bookId, played);
    final position = _clamp(requested, await _duration(bookId));
    final row = await _row(bookId);
    if (row != null && row.positionMs == position) return;
    await _ensureRow(bookId);
    await _update(bookId, ProgressCompanion(positionMs: Value(position)));
  });

  @override
  Future<void> markFinished(String bookId) async {
    await flush();
    await _db.transaction(() async {
      await _requireBook(bookId);
      final row = await _row(bookId);
      if (row != null && row.finished) return;
      final duration = await _duration(bookId);
      final before = _clamp(row?.positionMs ?? 0, duration);
      await _ensureRow(bookId);
      await _update(
        bookId,
        ProgressCompanion(
          finished: const Value(true),
          positionBeforeFinishMs: Value(before),
          positionMs: Value(duration > 0 ? duration : before),
        ),
      );
    });
  }

  @override
  Future<void> markUnfinished(String bookId) async {
    await flush();
    await _db.transaction(() async {
      await _requireBook(bookId);
      final row = await _row(bookId);
      if (row == null || !row.finished) return;
      await _update(
        bookId,
        ProgressCompanion(
          finished: const Value(false),
          positionBeforeFinishMs: const Value(null),
          positionMs: Value(row.positionBeforeFinishMs ?? row.positionMs),
        ),
      );
    });
  }

  @override
  Future<void> resetProgress(String bookId) async {
    await flush();
    await _db.transaction(() async {
      await _requireBook(bookId);
      await _ensureRow(bookId);
      await _update(
        bookId,
        const ProgressCompanion(
          positionMs: Value(0),
          finished: Value(false),
          positionBeforeFinishMs: Value(null),
          lastPauseAt: Value(null),
          lastPlayedAt: Value(null),
        ),
      );
      await clearPlayedRows(_db, bookId);
      await writeHeardBefore(_db, bookId, null);
    });
  }

  @override
  Future<List<PlayedSpan>> playedSpans(String bookId) async {
    final pending = _pendingPlayed[bookId];
    final stored = await readPlayedRows(_db, bookId);
    return pending == null ? stored : joinPlayed([...stored, ...pending]);
  }

  @override
  Future<bool?> heardBefore(String bookId) => readHeardBefore(_db, bookId);

  @override
  Future<void> answerHeardBefore(
    String bookId, {
    required bool heard,
    required int upToMs,
  }) => _db.transaction(() async {
    if (!await _bookExists(bookId)) return;
    if (await readHeardBefore(_db, bookId) != null) return;
    await writeHeardBefore(_db, bookId, heard);
    if (heard) await addPlayedRows(_db, bookId, [PlayedSpan(0, upToMs)]);
  });

  @override
  Future<void> recordPause(String bookId) async {
    await flush();
    await _setField(
      bookId,
      ProgressCompanion(lastPauseAt: Value(_timestamp())),
    );
  }

  @override
  Future<void> recordPlayed(String bookId) async {
    await flush();
    await _setField(
      bookId,
      ProgressCompanion(lastPlayedAt: Value(_timestamp())),
    );
  }

  @override
  Future<void> setSpeed(String bookId, double? speed) async {
    if (speed != null && !(speed >= minBookSpeed && speed <= maxBookSpeed)) {
      throw LibraryException(
        LibraryErrorKind.invalidSpeed,
        'Speed $speed is outside $minBookSpeed..$maxBookSpeed.',
      );
    }
    await _setField(bookId, ProgressCompanion(speed: Value(speed)));
  }

  @override
  Future<LibraryBook?> lastPlayedBook() async {
    final rows = await _lastPlayedQuery().get();
    return rows.isEmpty ? null : await _toBook(rows.first);
  }

  @override
  Stream<LibraryBook?> watchLastPlayedBook() => _lastPlayedQuery()
      .watch()
      .asyncMap((rows) async => rows.isEmpty ? null : _toBook(rows.first));

  /// The unfinished, played books, most recently played first, at most one.
  /// A finished or deleted book drops out, so the next most recent one is
  /// the answer.
  JoinedSelectStatement<HasResultSet, dynamic> _lastPlayedQuery() =>
      _db.select(_db.items).join([
          innerJoin(_db.progress, _db.progress.bookId.equalsExp(_db.items.id)),
        ])
        ..where(
          _db.items.kind.equalsValue(ItemKind.book) &
              _db.progress.finished.equals(false) &
              _db.progress.lastPlayedAt.isNotNull(),
        )
        ..orderBy([
          OrderingTerm.desc(_db.progress.lastPlayedAt),
          OrderingTerm.asc(_db.items.id),
        ])
        ..limit(1);

  Future<LibraryBook> _toBook(TypedResult result) async {
    final row = result.readTable(_db.items);
    final linked =
        await (_db.selectOnly(_db.bookParts)
              ..addColumns([_db.bookParts.id])
              ..where(
                _db.bookParts.bookId.equals(row.id) &
                    _db.bookParts.documentUri.isNotNull(),
              )
              ..limit(1))
            .get();
    return LibraryBook(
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
      isLinked: linked.isNotEmpty,
    );
  }

  /// Writes pending positions and stops the timer. Call before closing the
  /// database.
  Future<void> close() => flush();

  // -- helpers --------------------------------------------------------------

  int _clamp(int position, int duration) {
    if (position < 0) return 0;
    return duration > 0 && position > duration ? duration : position;
  }

  BookProgress _withPosition(BookProgress p, int position) => BookProgress(
    bookId: p.bookId,
    positionMs: position,
    finished: p.finished,
    positionBeforeFinishMs: p.positionBeforeFinishMs,
    lastPauseAt: p.lastPauseAt,
    speed: p.speed,
    lastPlayedAt: p.lastPlayedAt,
  );

  /// Total duration of the book's files in ms; 0 when unknown.
  Future<int> _duration(String bookId) async {
    final sum = _db.bookParts.durationMs.sum();
    final query = _db.selectOnly(_db.bookParts)
      ..addColumns([sum])
      ..where(_db.bookParts.bookId.equals(bookId));
    return (await query.getSingle()).read(sum) ?? 0;
  }

  Future<bool> _bookExists(String id) async =>
      await (_db.select(_db.items)
            ..where((t) => t.id.equals(id) & t.kind.equalsValue(ItemKind.book)))
          .getSingleOrNull() !=
      null;

  Future<void> _requireBook(String id) async {
    if (!await _bookExists(id)) {
      throw LibraryException(LibraryErrorKind.notFound, 'No book with id $id.');
    }
  }

  Future<ProgressData?> _row(String bookId) => (_db.select(
    _db.progress,
  )..where((t) => t.bookId.equals(bookId))).getSingleOrNull();

  Future<void> _ensureRow(String bookId) => _db
      .into(_db.progress)
      .insert(
        ProgressCompanion.insert(bookId: bookId),
        mode: InsertMode.insertOrIgnore,
      );

  Future<void> _update(String bookId, ProgressCompanion values) => (_db.update(
    _db.progress,
  )..where((t) => t.bookId.equals(bookId))).write(values);

  Future<void> _setField(String bookId, ProgressCompanion values) =>
      _db.transaction(() async {
        await _requireBook(bookId);
        await _ensureRow(bookId);
        await _update(bookId, values);
      });

  JoinedSelectStatement<HasResultSet, dynamic> _query(String bookId) =>
      _db.select(_db.items).join([
        leftOuterJoin(
          _db.progress,
          _db.progress.bookId.equalsExp(_db.items.id),
        ),
      ])..where(
        _db.items.id.equals(bookId) & _db.items.kind.equalsValue(ItemKind.book),
      );

  Future<BookProgress?> _read(String bookId) async {
    final rows = await _query(bookId).get();
    return rows.isEmpty ? null : _toProgress(rows.first);
  }

  BookProgress _toProgress(TypedResult row) {
    final p = row.readTableOrNull(_db.progress);
    final id = row.readTable(_db.items).id;
    if (p == null) return BookProgress(bookId: id);
    return BookProgress(
      bookId: id,
      positionMs: p.positionMs,
      finished: p.finished,
      positionBeforeFinishMs: p.positionBeforeFinishMs,
      lastPauseAt: p.lastPauseAt,
      speed: p.speed,
      lastPlayedAt: p.lastPlayedAt,
    );
  }
}
