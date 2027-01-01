/// Where the maps of the books and the words heard so far are kept
/// (follow-the-audio design D4): for the worker that makes maps and for the
/// Text tab that follows them.
///
/// Whatever is out of date or damaged is not there: it is removed when it is
/// met, and no reader sees an error. A map is out of date when the text or the
/// audio file is another one, both told by what the library knows about them
/// already (no file is opened): see `DriftAudioTextMapStore`.
library;

import 'book_audio_map.dart';
import 'heard_piece.dart';
import 'map_result.dart';

/// How far the map of a book is.
enum BookMapState {
  /// Nothing was listened to, or there is no text or no audio.
  notBegun,

  /// Some of the audio was listened to and there is work left.
  inPart,

  /// Every audio file has its map.
  done,

  /// Text and audio do not fit: [BookMapStatus.refusal] says why.
  refused,

  /// All that is left are files that brought the app down.
  leftOut,

  /// The listener stopped the work before its end.
  stopped,
}

/// How far the map of one audio file is.
final class FileMapStatus {
  /// See the fields.
  const FileMapStatus({
    required this.durationMs,
    this.heardMs = 0,
    this.isDone = false,
    this.isLeftOut = false,
  });

  /// Length of the file.
  final int durationMs;

  /// How much of it was listened to.
  final int heardMs;

  /// Whether its map is final. A file without a length has nothing to do.
  final bool isDone;

  /// Whether it is passed over because it brought the app down.
  final bool isLeftOut;

  @override
  bool operator ==(Object other) =>
      other is FileMapStatus &&
      other.durationMs == durationMs &&
      other.heardMs == heardMs &&
      other.isDone == isDone &&
      other.isLeftOut == isLeftOut;

  @override
  int get hashCode => Object.hash(durationMs, heardMs, isDone, isLeftOut);

  @override
  String toString() =>
      'FileMapStatus($heardMs of $durationMs ms, done: $isDone, '
      'left out: $isLeftOut)';
}

/// How far the map of a book is, and of each of its files.
final class BookMapStatus {
  /// The status that follows from its parts.
  factory BookMapStatus({
    List<FileMapStatus> files = const [],
    MapRefusal? refusal,
    bool isStopped = false,
  }) {
    final open = files.where((f) => !f.isDone);
    final state = switch (null) {
      _ when refusal != null => BookMapState.refused,
      _ when files.any((f) => f.durationMs > 0) && open.isEmpty =>
        BookMapState.done,
      _ when isStopped => BookMapState.stopped,
      _ when open.isNotEmpty && open.every((f) => f.isLeftOut) =>
        BookMapState.leftOut,
      _ when files.any((f) => f.heardMs > 0) => BookMapState.inPart,
      _ => BookMapState.notBegun,
    };
    return BookMapStatus._(state, refusal, List.unmodifiable(files));
  }

  const BookMapStatus._(this.state, this.refusal, this.files);

  /// See [BookMapState].
  final BookMapState state;

  /// Why there is no map, for [BookMapState.refused].
  final MapRefusal? refusal;

  /// One per audio file, in the order of the book; empty without text or
  /// audio.
  final List<FileMapStatus> files;

  /// How much of the book was listened to.
  int get heardMs => files.fold(0, (sum, f) => sum + f.heardMs);

  /// Length of the audio.
  int get durationMs => files.fold(0, (sum, f) => sum + f.durationMs);

  @override
  bool operator ==(Object other) {
    if (other is! BookMapStatus ||
        other.state != state ||
        other.refusal != refusal ||
        other.files.length != files.length) {
      return false;
    }
    for (var f = 0; f < files.length; f++) {
      if (other.files[f] != files[f]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(state, refusal, Object.hashAll(files));

  @override
  String toString() =>
      'BookMapStatus(${state.name}, ${refusal?.name}, $heardMs of '
      '$durationMs ms, ${files.length} files)';
}

/// The text and the audio files that a run of the work is about. What the run
/// keeps is taken only as long as the book still has exactly these.
final class MapBasis {
  /// Made by a store.
  const MapBasis({
    required this.bookId,
    required this.textId,
    required this.textPrint,
    required this.files,
  });

  /// The book.
  final String bookId;

  /// Its linked text.
  final String textId;

  /// Fingerprint of the text.
  final String textPrint;

  /// The audio files in the order of the book.
  final List<({String id, String print, int durationMs})> files;

  /// Length of each audio file, as a map maker takes them.
  List<int> get fileDurationsMs => [for (final f in files) f.durationMs];

  /// Fingerprint of all audio files.
  String get audioPrint => [for (final f in files) f.print].join(' ');

  @override
  bool operator ==(Object other) {
    if (other is! MapBasis ||
        other.bookId != bookId ||
        other.textId != textId ||
        other.textPrint != textPrint ||
        other.files.length != files.length) {
      return false;
    }
    for (var f = 0; f < files.length; f++) {
      if (other.files[f] != files[f]) return false;
    }
    return true;
  }

  @override
  int get hashCode =>
      Object.hash(bookId, textId, textPrint, Object.hashAll(files));

  @override
  String toString() => 'MapBasis($bookId, $textId, ${files.length} files)';
}

/// Keeps maps, words heard and how far the work is.
///
/// Every `Future<bool>` is false, and nothing was written, when the book no
/// longer has the text and the audio of the [MapBasis]: the run is over.
abstract interface class AudioTextMapStore {
  /// The map of [bookId] with every part that is there, also of files that are
  /// not done, and again whenever a part is added or goes; null without any.
  /// [textWords] is the number of words of the text as its word index counts
  /// them (`mapWordSpace`): a map of another number is out of date.
  Stream<BookAudioMap?> watchMap(String bookId, {required int textWords});

  /// How far the map of [bookId] is, and again at every change.
  Stream<BookMapStatus> watchStatus(String bookId);

  /// See [watchStatus].
  Future<BookMapStatus> status(String bookId);

  /// What a run for [bookId] is about, or null when the book has no linked
  /// text or no audio.
  Future<MapBasis?> basisOf(String bookId);

  /// The pieces kept of the files that are not done, in the order of the book.
  Future<List<HeardPiece>> heard(MapBasis basis);

  /// Keeps [piece], in one small write. Throws an [ArgumentError] when it lies
  /// outside its file or overlaps a piece that is there.
  Future<bool> keepHeard(MapBasis basis, HeardPiece piece);

  /// Keeps the maps in [map] of all files that are not done yet. The files in
  /// [done] are final: their words heard are deleted in the same step.
  ///
  /// This writes the whole map of each file that changed (about 22 kB for an
  /// hour of audio), so for one long file not after every piece: when
  /// following can begin, then about once a minute of work and when the work
  /// pauses. What is not in the map yet is in the words heard.
  Future<bool> keepMap(
    MapBasis basis,
    BookAudioMap map, {
    Set<int> done = const {},
  });

  /// The work on [file] begins. Gives how often it began before without
  /// [paused] after it: 0 when the last run ended in order, 1 when one was cut
  /// off (a crash, or the app was closed), 2 or more when the runs since did
  /// not even keep one piece. Null in place of false.
  Future<int?> begin(MapBasis basis, int file);

  /// The work on [file] ended in order.
  Future<bool> paused(MapBasis basis, int file);

  /// Passes over [file] until [askAgain]. What is there of it stays.
  Future<bool> leaveOut(MapBasis basis, int file);

  /// Text and audio do not fit: removes the maps and all words heard, and
  /// remembers [why].
  Future<bool> refuse(MapBasis basis, MapRefusal why);

  /// The listener stopped the work. What is done stays usable.
  Future<void> stop(String bookId);

  /// The listener asks for the map (again): takes back [stop], a refusal and
  /// [leaveOut].
  Future<void> askAgain(String bookId);

  /// The listener turned "Follow the audio" off: removes the words heard of
  /// all books and the maps of files that are not done. Finished maps stay.
  Future<void> forgetUnfinished();

  /// Removes what is out of date in all books. For the start of the app.
  Future<void> cleanUp();
}
