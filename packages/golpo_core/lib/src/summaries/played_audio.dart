/// Which audio of a book was really played (add-book-summaries design D5).
///
/// The library stores where the listener IS (`progress.position_ms`). A jump
/// writes that too, and "finished" is also set by hand or by playing the last
/// minute after a jump, so neither says what was heard. [PlayedAudio] is the
/// one thing the summaries need beyond that. The player records it with every
/// position it saves, and the library's `ProgressStore` keeps it.
library;

/// A stretch of audio that was played, in milliseconds of the book's own
/// timeline (media time, whatever the speed).
final class PlayedSpan {
  /// Audio from [startMs] up to [endMs].
  const PlayedSpan(this.startMs, this.endMs);

  /// Where playing began.
  final int startMs;

  /// Where it stopped.
  final int endMs;

  /// How much audio it is.
  int get lengthMs => endMs - startMs;

  @override
  bool operator ==(Object other) =>
      other is PlayedSpan && other.startMs == startMs && other.endMs == endMs;

  @override
  int get hashCode => Object.hash(startMs, endMs);

  @override
  String toString() => 'PlayedSpan($startMs-$endMs)';
}

/// What was played of each book.
abstract interface class PlayedAudio {
  /// The played stretches of [bookId], in any order; they may touch or
  /// overlap. Empty when nothing is known. A seek, a skip or a chapter jump
  /// ends a stretch and never adds what it passed over. "Reset progress"
  /// empties them; marking a book finished adds nothing.
  Future<List<PlayedSpan>> playedSpans(String bookId);
}

/// The cautious answer while nothing records what was played: nothing was.
final class NoPlayedAudio implements PlayedAudio {
  /// Creates it.
  const NoPlayedAudio();

  @override
  Future<List<PlayedSpan>> playedSpans(String bookId) async => const [];
}

/// The rules that turn played stretches into what counts as heard.
abstract final class HeardRules {
  /// Stretches this near to each other are one: a recorder's rounding.
  static const joinMs = 1000;

  /// A shorter stretch, on its own, is not listening but looking for a place.
  static const shortestMs = 10000;

  /// A listener who skips a little and goes on has heard "it": a gap of at
  /// most this length is closed, if more than the gap was played on both
  /// sides.
  static const longestGapMs = 120000;
}

/// [spans] in order, with those that touch, overlap or lie no more than
/// [HeardRules.joinMs] apart joined. Impossible ones are left out.
List<PlayedSpan> joinPlayed(Iterable<PlayedSpan> spans) => _join(
  [
    for (final s in spans)
      if (s.startMs >= 0 && s.lengthMs > 0) s,
  ]..sort((a, b) => a.startMs.compareTo(b.startMs)),
  (_, _, gap) => gap <= HeardRules.joinMs,
);

/// The stretches of a book that count as heard, in order and apart. Skipping
/// through a book in small steps gives none, and a jump ahead never closes
/// what it left out.
List<PlayedSpan> heardRuns(Iterable<PlayedSpan> played) {
  final joined = joinPlayed(played);
  return _join(
    [
      for (final s in joined)
        if (s.lengthMs >= HeardRules.shortestMs) s,
    ],
    (a, b, gap) =>
        gap <= HeardRules.longestGapMs &&
        gap <= a.lengthMs &&
        gap <= b.lengthMs,
  );
}

List<PlayedSpan> _join(
  List<PlayedSpan> spans,
  bool Function(PlayedSpan a, PlayedSpan b, int gapMs) together,
) {
  final out = <PlayedSpan>[];
  for (final s in spans) {
    if (out.isNotEmpty && together(out.last, s, s.startMs - out.last.endMs)) {
      final last = out.removeLast();
      out.add(
        PlayedSpan(last.startMs, s.endMs > last.endMs ? s.endMs : last.endMs),
      );
    } else {
      out.add(s);
    }
  }
  return out;
}
