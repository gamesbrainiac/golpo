/// What came out of comparing the words heard with the text.
library;

import 'book_audio_map.dart';

/// Why there is no map.
enum MapRefusal {
  /// What was heard is not in the text: another book, another translation or
  /// another language.
  otherText,

  /// What was heard is in the text, but the text has much more: a shortened
  /// reading, or a text with several books.
  textMuchLonger,

  /// No words were heard in the whole audio.
  nothingHeard,

  /// The text has no words to compare.
  emptyText,

  /// More words than are compared.
  tooLong,
}

/// The state of a map after the words heard so far.
sealed class MapResult {
  const MapResult({required this.heardWords, required this.foundWords});

  /// Words heard so far.
  final int heardWords;

  /// Words of the text found among them.
  final int foundWords;
}

/// Text and audio fit, and [map] can be used for the parts listened to.
final class MapFits extends MapResult {
  /// See [map].
  const MapFits(
    this.map, {
    required super.heardWords,
    required super.foundWords,
  });

  /// The map. Of a book that is not done it grows with every piece; what is
  /// more than `kUnsureWords` heard words before the end of a part stays.
  final BookAudioMap map;

  @override
  String toString() => 'MapFits($foundWords of $heardWords heard words, $map)';
}

/// Too little was heard to say whether text and audio fit.
final class MapUndecided extends MapResult {
  /// See [MapUndecided].
  const MapUndecided({required super.heardWords, required super.foundWords});

  @override
  String toString() => 'MapUndecided($foundWords of $heardWords heard words)';
}

/// Text and audio do not fit: there is no map, and the estimate stays. Before
/// the whole book was heard this is a reason to stop the work; more words may
/// still change it.
final class MapRefused extends MapResult {
  /// See [reason].
  const MapRefused(
    this.reason, {
    required super.heardWords,
    required super.foundWords,
  });

  /// Why.
  final MapRefusal reason;

  @override
  String toString() =>
      'MapRefused(${reason.name}, $foundWords of $heardWords heard words)';
}
