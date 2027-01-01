/// The store in memory, for tests of the worker and of the Text tab.
library;

import 'dart:async';

import 'audio_text_map.dart';
import 'audio_text_map_store.dart';
import 'book_audio_map.dart';
import 'heard_piece.dart';
import 'map_join.dart';
import 'map_result.dart';

final class _Book {
  _Book(this.basis);

  final MapBasis basis;
  late final List<AudioTextMap?> maps = List.filled(basis.files.length, null);
  late final List<int> starts = List.filled(basis.files.length, 0);
  final Set<int> done = {};
  final Set<int> leftOut = {};
  final List<HeardPiece> pieces = [];
  MapRefusal? refusal;
  var stopped = false;
}

/// Behaves like `DriftAudioTextMapStore`; the same tests run over both. The
/// books are given with [setBook].
final class FakeAudioTextMapStore implements AudioTextMapStore {
  final Map<String, _Book> _books = {};
  final StreamController<void> _changes = StreamController.broadcast(
    sync: true,
  );

  /// Gives [bookId] audio files of [fileDurationsMs] and the text [textId], or
  /// takes the text away with null. Anything but the same again is another
  /// book to the maps: they are gone.
  void setBook(
    String bookId, {
    required List<int> fileDurationsMs,
    String? textId = 'text',
  }) {
    final basis = textId == null || fileDurationsMs.isEmpty
        ? null
        : MapBasis(
            bookId: bookId,
            textId: textId,
            textPrint: textId,
            files: [
              for (final (f, ms) in fileDurationsMs.indexed)
                (id: '$bookId-$f', print: '$ms', durationMs: ms),
            ],
          );
    if (_books[bookId]?.basis == basis) return;
    basis == null ? _books.remove(bookId) : _books[bookId] = _Book(basis);
    _changes.add(null);
  }

  @override
  Stream<BookAudioMap?> watchMap(String bookId, {required int textWords}) =>
      _watch(() => _mapOf(bookId, textWords), (a, b) {
        if (a == null || b == null) return a == b;
        return a.files.length == b.files.length &&
            a.files.indexed.every((e) => identical(e.$2, b.files[e.$1]));
      });

  BookAudioMap? _mapOf(String bookId, int textWords) {
    final maps = [
      for (final map in _books[bookId]?.maps ?? const <AudioTextMap?>[])
        map?.textWords == textWords ? map : null,
    ];
    return maps.every((m) => m == null) ? null : BookAudioMap(maps);
  }

  @override
  Stream<BookMapStatus> watchStatus(String bookId) =>
      _watch(() => _statusOf(bookId), (a, b) => a == b);

  Stream<T> _watch<T>(T Function() read, bool Function(T, T) same) =>
      Stream<T>.multi((out) {
        out.add(read());
        final changes = _changes.stream.listen((_) => out.add(read()));
        out.onCancel = changes.cancel;
      }).distinct(same);

  @override
  Future<BookMapStatus> status(String bookId) async => _statusOf(bookId);

  BookMapStatus _statusOf(String bookId) {
    final book = _books[bookId];
    if (book == null) return BookMapStatus();
    return BookMapStatus(
      refusal: book.refusal,
      isStopped: book.stopped,
      files: [
        for (final (f, file) in book.basis.files.indexed)
          if (file.durationMs == 0 || book.done.contains(f))
            FileMapStatus(
              durationMs: file.durationMs,
              heardMs: file.durationMs,
              isDone: true,
            )
          else
            FileMapStatus(
              durationMs: file.durationMs,
              heardMs: book.pieces
                  .where((p) => p.file == f)
                  .fold(0, (sum, p) => sum + p.toMs - p.fromMs),
              isLeftOut: book.leftOut.contains(f),
            ),
      ],
    );
  }

  @override
  Future<MapBasis?> basisOf(String bookId) async => _books[bookId]?.basis;

  @override
  Future<List<HeardPiece>> heard(MapBasis basis) async => [
    ...?_of(basis)?.pieces,
  ]..sort((a, b) => a.file != b.file ? a.file - b.file : a.fromMs - b.fromMs);

  _Book? _of(MapBasis basis) {
    final book = _books[basis.bookId];
    return book?.basis == basis ? book : null;
  }

  Future<bool> _write(MapBasis basis, void Function(_Book) write) async {
    final book = _of(basis);
    if (book == null) return false;
    write(book);
    _changes.add(null);
    return true;
  }

  @override
  Future<bool> keepHeard(MapBasis basis, HeardPiece piece) =>
      _write(basis, (book) {
        final HeardPiece(:file, :fromMs, :toMs) = piece;
        if (fromMs < 0 ||
            toMs <= fromMs ||
            toMs > basis.files[file].durationMs ||
            book.done.contains(file) ||
            book.pieces.any(
              (p) => p.file == file && p.fromMs < toMs && p.toMs > fromMs,
            )) {
          throw ArgumentError.value(piece, 'piece');
        }
        book.pieces.add(piece);
        if (book.starts[file] > 1) book.starts[file] = 1;
      });

  @override
  Future<bool> keepMap(
    MapBasis basis,
    BookAudioMap map, {
    Set<int> done = const {},
  }) => _write(basis, (book) {
    if (map.files.length != basis.files.length ||
        done.any((f) => map.files[f] == null && !book.done.contains(f))) {
      throw ArgumentError.value(map, 'map');
    }
    final joined = joinMaps([
      for (final (f, kept) in book.maps.indexed)
        book.done.contains(f) ? kept : null,
    ], map.files);
    for (final (f, next) in joined.indexed) {
      if (next != null) book.maps[f] = next;
    }
    book.done.addAll(done);
    book.pieces.removeWhere((p) => done.contains(p.file));
    for (final f in done) {
      book.starts[f] = 0;
    }
  });

  @override
  Future<int?> begin(MapBasis basis, int file) async {
    int? before;
    await _write(basis, (book) => before = book.starts[file]++);
    return before;
  }

  @override
  Future<bool> paused(MapBasis basis, int file) =>
      _write(basis, (book) => book.starts[file] = 0);

  @override
  Future<bool> leaveOut(MapBasis basis, int file) =>
      _write(basis, (book) => book.leftOut.add(file));

  @override
  Future<bool> refuse(MapBasis basis, MapRefusal why) =>
      _write(basis, (_) => _books[basis.bookId] = _Book(basis)..refusal = why);

  @override
  Future<void> stop(String bookId) async {
    _books[bookId]?.stopped = true;
    _changes.add(null);
  }

  @override
  Future<void> askAgain(String bookId) async {
    final book = _books[bookId];
    if (book == null) return;
    book
      ..stopped = false
      ..refusal = null
      ..leftOut.clear()
      ..starts.fillRange(0, book.starts.length, 0);
    _changes.add(null);
  }

  @override
  Future<void> forgetUnfinished() async {
    for (final book in _books.values) {
      book.pieces.clear();
      for (var f = 0; f < book.maps.length; f++) {
        if (book.done.contains(f)) continue;
        book.maps[f] = null;
        book.starts[f] = 0;
        book.leftOut.remove(f);
      }
    }
    _changes.add(null);
  }

  @override
  Future<void> cleanUp() async {}
}
