/// The map maker away from the main isolate: reading and comparing a whole
/// book takes seconds.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:isolate';

import '../../model/text_cache_store.dart';
import '../../model/text_model.dart';
import '../../position/word_index.dart';
import '../heard_piece.dart';
import '../map_maker.dart';
import '../map_result.dart';
import '../map_text.dart';

/// Why a map maker gave no answer.
enum MapWorkProblem {
  /// [IsolateMapMaker.close] was called.
  closed,

  /// A chapter of the text is missing, damaged or not the one counted.
  textUnreadable,

  /// The pieces lie outside the audio or overlap.
  badPiece,

  /// It ended by itself, as when memory ran out.
  failed,
}

/// No answer; see [problem].
final class MapWorkException implements Exception {
  /// See [problem] and [cause].
  const MapWorkException(this.problem, [this.cause]);

  /// What happened.
  final MapWorkProblem problem;

  /// The type of an error, never its text: that could quote the book.
  final String? cause;

  @override
  String toString() =>
      'MapWorkException(${problem.name}${cause == null ? '' : ', $cause'})';
}

/// A [MapMaker] in an isolate of its own, which keeps the text and the words
/// heard until [close].
final class IsolateMapMaker {
  IsolateMapMaker._();

  /// Starts with the text whose chapters [store] keeps as [manifest] lists
  /// them and [index] counts them, and audio files of [fileDurationsMs] in the
  /// order of the book. Returns at once; the text is read in the isolate.
  factory IsolateMapMaker({
    required TextCacheStore store,
    required TextManifest manifest,
    required WordIndex index,
    required List<int> fileDurationsMs,
  }) {
    final maker = IsolateMapMaker._();
    unawaited(
      maker._start(
        _Book(store, manifest, index, List.unmodifiable(fileDurationsMs)),
      ),
    );
    return maker;
  }

  final ReceivePort _port = ReceivePort('golpo-map');
  final Queue<_Request> _sent = Queue();
  final List<_Request> _waiting = [];
  Isolate? _isolate;
  SendPort? _to;
  MapWorkException? _over;

  Future<void> _start(_Book book) async {
    _port.listen(_answer);
    try {
      final isolate = await Isolate.spawn(
        _main,
        (book, _port.sendPort),
        onExit: _port.sendPort,
        debugName: 'golpo-map',
      );
      if (_over != null) {
        isolate.kill(priority: Isolate.immediate);
      } else {
        _isolate = isolate;
      }
    } on Object catch (e) {
      _end(MapWorkException(MapWorkProblem.failed, '${e.runtimeType}'));
    }
  }

  void _answer(Object? message) {
    switch (message) {
      case SendPort():
        _to = message;
        for (final request in _waiting) {
          _send(request);
        }
        _waiting.clear();
      case MapResult():
        _sent.removeFirst().answer.complete(message);
      case MapWorkException(problem: MapWorkProblem.badPiece):
        _sent.removeFirst().answer.completeError(message);
      case MapWorkException():
        _end(message);
      default:
        _end(const MapWorkException(MapWorkProblem.failed));
    }
  }

  void _send(_Request request) {
    _sent.add(request);
    _to!.send((request.pieces, request.nearWord));
  }

  /// Adds [pieces] and gives the state of the map after them; with none, the
  /// state as it is. [nearWord] is the hint of [MapMaker.add] for the first
  /// piece.
  ///
  /// Words kept from an earlier run go in as one call with many pieces.
  /// Throws a [MapWorkException] when there is no answer; after
  /// [MapWorkProblem.badPiece] the maker goes on with the pieces before the
  /// bad one.
  Future<MapResult> add(List<HeardPiece> pieces, {int? nearWord}) {
    final over = _over;
    if (over != null) return Future.error(over);
    final request = _Request(List.of(pieces), nearWord);
    _to == null ? _waiting.add(request) : _send(request);
    return request.answer.future;
  }

  /// Ends the work at once, also in the middle of a comparison, and frees its
  /// memory. Answers still awaited throw [MapWorkProblem.closed].
  void close() => _end(const MapWorkException(MapWorkProblem.closed));

  void _end(MapWorkException why) {
    if (_over != null) return;
    _over = why;
    _isolate?.kill(priority: Isolate.immediate);
    _port.close();
    for (final request in [..._sent, ..._waiting]) {
      request.answer.completeError(why);
    }
    _sent.clear();
    _waiting.clear();
  }
}

final class _Request {
  _Request(this.pieces, this.nearWord);

  final List<HeardPiece> pieces;
  final int? nearWord;
  final Completer<MapResult> answer = Completer();
}

final class _Book {
  _Book(this.store, this.manifest, this.index, this.fileDurationsMs);

  final TextCacheStore store;
  final TextManifest manifest;
  final WordIndex index;
  final List<int> fileDurationsMs;
}

Future<void> _main((_Book, SendPort) start) async {
  final (book, reply) = start;
  final port = ReceivePort('golpo-map-work');
  reply.send(port.sendPort);
  try {
    final builder = MapTextBuilder(book.index);
    for (var c = 0; c < book.manifest.chapters.length; c++) {
      switch (await book.store.readChapter(book.manifest, c)) {
        case TextChapterReady(:final chapter):
          builder.addChapter(chapter);
        case TextChapterRebuildNeeded():
          throw MapTextException(c);
      }
    }
    final maker = MapMaker(
      text: builder.finish(),
      fileDurationsMs: book.fileDurationsMs,
    );
    await for (final message in port) {
      final (pieces, nearWord) = message as (List<HeardPiece>, int?);
      try {
        for (final (p, piece) in pieces.indexed) {
          maker.add(piece, nearWord: p == 0 ? nearWord : null);
        }
      } on ArgumentError {
        reply.send(const MapWorkException(MapWorkProblem.badPiece));
        continue;
      }
      reply.send(maker.result());
    }
  } on MapTextException catch (e) {
    Isolate.exit(
      reply,
      MapWorkException(MapWorkProblem.textUnreadable, '${e.runtimeType}'),
    );
  } on Object catch (e) {
    Isolate.exit(
      reply,
      MapWorkException(MapWorkProblem.failed, '${e.runtimeType}'),
    );
  }
}
