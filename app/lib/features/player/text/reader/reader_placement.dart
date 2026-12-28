import 'package:golpo_core/golpo_core.dart';

// What the auto-scroll controller (add-companion-texts task 3.21) asks of the
// reader and what the reader answers: the place the margin marker is drawn at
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

/// The estimated place the margin marker ends at: [fraction] of the way down
/// block [block] of text chapter [chapter], and how it goes on from there.
final class ReaderMarker {
  const ReaderMarker({
    required this.chapter,
    required this.block,
    required this.fraction,
    this.perSecond = 0,
    this.atOnce = false,
  });

  final int chapter;
  final int block;

  /// In `[0, 1]`.
  final double fraction;

  /// How much [fraction] grows in a second from now on: the narrator's pace at
  /// the present playback speed, 0 while the audio stands still.
  final double perSecond;

  /// Whether the place is new because the audio was moved (a seek), so that it
  /// is shown at once and not as a correction.
  final bool atOnce;

  @override
  bool operator ==(Object other) =>
      other is ReaderMarker &&
      other.chapter == chapter &&
      other.block == block &&
      other.fraction == fraction &&
      other.perSecond == perSecond &&
      other.atOnce == atOnce;

  @override
  int get hashCode => Object.hash(chapter, block, fraction, perSecond, atOnce);

  @override
  String toString() =>
      'ReaderMarker($chapter, $block, $fraction, $perSecond a second'
      '${atOnce ? ', at once' : ''})';
}

/// What the auto-scroll controller needs of the reader (the reader's
/// controller implements it; tests may fake it).
abstract interface class ReaderPlacer {
  /// Whether the text is laid out and a place can be put on screen.
  bool get isReady;

  /// Where the estimated place, the end of the margin marker, sits in the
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

  /// Draws the margin marker at [marker], or nowhere when null.
  void setMarker(ReaderMarker? marker);
}
