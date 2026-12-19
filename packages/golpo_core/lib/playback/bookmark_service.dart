/// Bookmark rules: validation, the duplicate guard and note conversion.
library;

import 'bookmark.dart';
import 'bookmark_store.dart';
import 'clock.dart';

/// Adds, edits and deletes bookmarks over a [BookmarkStore].
///
/// - **Positions** are milliseconds like the progress store's. Negative is
///   rejected; a position beyond the book's duration is accepted, because a
///   file change can shorten a book after the bookmark was made (the player
///   clamps when jumping).
/// - **Duplicate guard.** Two bookmarks are at "the same second" when their
///   positions share the same whole second (`positionMs ~/ 1000`). Adding a
///   manual bookmark where a manual one exists returns the existing one and
///   writes nothing; an automatic bookmark is also skipped when any bookmark
///   is in that second. A manual bookmark may sit beside an automatic one.
/// - **Notes** are trimmed; empty means none; longer than [maxNoteLength]
///   characters is rejected.
/// - **Conversion.** Giving an automatic bookmark a note makes it manual, so
///   the cap never prunes it. Clearing a note never turns a manual bookmark
///   automatic.
///
/// Writes run one after the other, so two adds at the same second cannot both
/// pass the guard.
final class BookmarkService {
  /// Creates the service; [clock] stamps new bookmarks.
  BookmarkService(this._store, {this._clock = const SystemClock()});

  /// The longest note, in characters.
  static const int maxNoteLength = 500;

  /// The most automatic bookmarks one book keeps; adding one more drops the
  /// oldest automatic one. Manual bookmarks never count and are never
  /// dropped.
  static const int maxAutomatic = 20;

  final BookmarkStore _store;
  final Clock _clock;
  Future<void> _tail = Future<void>.value();

  Future<T> _serial<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  /// Adds a manual bookmark with an optional [note].
  Future<BookmarkAdded> add(
    String bookId,
    int positionMs, {
    String? note,
  }) async => _add(bookId, positionMs, BookmarkKind.manual, _checkNote(note));

  /// Adds an automatic bookmark (no note), then drops the oldest automatic
  /// ones beyond [maxAutomatic] (manual bookmarks are never dropped).
  Future<BookmarkAdded> addAutomatic(String bookId, int positionMs) async =>
      _add(bookId, positionMs, BookmarkKind.automatic, null);

  Future<BookmarkAdded> _add(
    String bookId,
    int positionMs,
    BookmarkKind kind,
    String? note,
  ) {
    _checkPosition(positionMs);
    return _serial(() async {
      final second = positionMs ~/ 1000 * 1000;
      final same = await _store.inRange(bookId, second, second + 1000);
      for (final b in same) {
        if (kind == BookmarkKind.automatic || b.isManual) {
          return BookmarkAdded(b, created: false);
        }
      }
      final added = await _store.insert(
        bookId: bookId,
        positionMs: positionMs,
        createdAt: _clock.now(),
        kind: kind,
        note: note,
      );
      if (kind == BookmarkKind.automatic) {
        final extra =
            await _store.count(bookId, kind: BookmarkKind.automatic) -
            maxAutomatic;
        if (extra > 0) {
          for (final old in await _store.oldestAutomatic(
            bookId,
            limit: extra,
          )) {
            await _store.delete(old.id);
          }
        }
      }
      return BookmarkAdded(added, created: true);
    });
  }

  /// Sets or clears (null or blank) the note of [id] and returns the stored
  /// bookmark; an automatic bookmark given a note becomes manual. Throws
  /// [BookmarkFailure.notFound].
  Future<Bookmark> setNote(int id, String? note) async {
    final clean = _checkNote(note);
    return _serial(() async {
      final current = await _store.get(id);
      if (current == null) throw _notFound(id);
      final kind = clean != null ? BookmarkKind.manual : current.kind;
      final updated = await _store.update(id, note: clean, kind: kind);
      if (updated == null) throw _notFound(id);
      return updated;
    });
  }

  /// Deletes [id]; returns what was deleted (keep it for [restore]), or null
  /// when it did not exist.
  Future<Bookmark?> delete(int id) => _serial(() async {
    final current = await _store.get(id);
    if (current == null) return null;
    await _store.delete(id);
    return current;
  });

  /// Puts back a bookmark returned by [delete], unchanged (id and created
  /// time included).
  Future<void> restore(Bookmark bookmark) =>
      _serial(() => _store.restore(bookmark));

  /// The bookmark [id], or null.
  Future<Bookmark?> get(int id) => _store.get(id);

  /// The bookmarks of [bookId] by position.
  Future<List<Bookmark>> list(String bookId) => _store.list(bookId);

  /// The list of [bookId] now and after each change.
  Stream<List<Bookmark>> watch(String bookId) => _store.watch(bookId);

  /// How many bookmarks [bookId] has, of [kind] when given.
  Future<int> count(String bookId, {BookmarkKind? kind}) =>
      _store.count(bookId, kind: kind);

  /// The [limit] oldest automatic bookmarks of [bookId], oldest first (the
  /// automatic bookmark cap reads this).
  Future<List<Bookmark>> oldestAutomatic(String bookId, {required int limit}) =>
      _store.oldestAutomatic(bookId, limit: limit);

  BookmarkException _notFound(int id) =>
      BookmarkException(BookmarkFailure.notFound, 'No bookmark $id');

  void _checkPosition(int positionMs) {
    if (positionMs < 0) {
      throw BookmarkException(
        BookmarkFailure.invalidPosition,
        'Position $positionMs ms is negative',
      );
    }
  }

  String? _checkNote(String? note) {
    final clean = note?.trim();
    if (clean == null || clean.isEmpty) return null;
    if (clean.length > maxNoteLength) {
      throw BookmarkException(
        BookmarkFailure.noteTooLong,
        'Note has ${clean.length} characters, at most $maxNoteLength',
      );
    }
    return clean;
  }
}
