import 'package:golpo_core/golpo_core.dart';

// What the auto-scroll controller (add-companion-texts task 3.21) asks of the
// reader and what the reader answers: the estimated place it is told of
// and how an automatic scroll ended. Addresses are blocks and a fraction of a
// block, never pixels.

/// How [ReaderPlacer.placeAt] ended.
enum ReaderPlacement {
  /// The place is where it was asked to be.
  finished,

  /// The user took the text over before the scroll ended.
  interrupted,

  /// The reader could not do it (not ready, no such block, a failed chapter).
  unavailable,
}

/// The estimated place: [fraction] of the way down block [block] of text
/// chapter [chapter]. Nothing is drawn for it; the paragraph it is in is given
/// the label [readerMarkerLabel] for screen readers.
final class ReaderMarker {
  const ReaderMarker({
    required this.chapter,
    required this.block,
    required this.fraction,
  });

  final int chapter;
  final int block;

  /// In `[0, 1]`.
  final double fraction;

  @override
  bool operator ==(Object other) =>
      other is ReaderMarker &&
      other.chapter == chapter &&
      other.block == block &&
      other.fraction == fraction;

  @override
  int get hashCode => Object.hash(chapter, block, fraction);

  @override
  String toString() => 'ReaderMarker($chapter, $block, $fraction)';
}

/// What the auto-scroll controller needs of the reader (the reader's
/// controller implements it; tests may fake it).
abstract interface class ReaderPlacer {
  /// Whether the text is laid out and a place can be put on screen.
  bool get isReady;

  /// Where the estimated place sits in the
  /// viewport, see [ViewportFacts].
  ViewportFacts viewportFacts(int chapter, int block, double fraction);

  /// Puts the place [fraction] down block [block] of text chapter [chapter]
  /// at [anchor] of the viewport's height. A block that is laid out is
  /// scrolled to, with an ease-out over [duration] when [animated]; one that
  /// is not (another chapter, not built) is landed on at once, whatever
  /// [animated] says. The place is never given in pixels.
  Future<ReaderPlacement> placeAt({
    required int chapter,
    required int block,
    required double fraction,
    required double anchor,
    required bool animated,
    Duration duration = Duration.zero,
  });

  /// Tells the reader the estimated place, or none when null.
  void setMarker(ReaderMarker? marker);
}
