/// Long work on book text that leaves the screen time to draw (add-book-
/// summaries design D21).
library;

/// Lets other work run when this has taken long enough. Call [giveWay] often:
/// it costs nothing until then.
final class Pace {
  final Stopwatch _watch = Stopwatch()..start();

  Future<void> giveWay() async {
    if (isDue) await rest();
  }

  /// Whether it is time to [rest], for a loop too tight for an `await` in each
  /// round.
  bool get isDue => _watch.elapsedMilliseconds >= 8;

  Future<void> rest() async {
    await Future<void>.delayed(Duration.zero);
    _watch.reset();
  }
}
