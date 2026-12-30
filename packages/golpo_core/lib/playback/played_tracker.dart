/// Which audio was played, told from the positions the player reports
/// (add-book-summaries design D15).
library;

import '../src/summaries/played_audio.dart';

/// Follows the position of one loaded book while it plays.
///
/// A position belongs to the running stretch when playing can have reached it
/// since the last one: not before it, and not further than the time that
/// passed at the current speed, plus [slackMs]. Everything else is a jump and
/// starts a new stretch, also when nobody called [stop] (another device moved
/// the player, a file turned out longer than its tag says). So what is
/// recorded is at most a rounding more than what was heard, and may be a
/// little less.
final class PlayedTracker {
  /// How far reported positions may run ahead of the clock.
  static const slackMs = 1000;

  /// Ended stretches that no write has stored yet.
  List<PlayedSpan> _ended = [];
  int? _startMs;
  int _endMs = 0;
  DateTime? _at;

  /// The book plays at [position] now, at [speed].
  void at(Duration position, DateTime now, {required double speed}) {
    final ms = position.inMilliseconds;
    final last = _at;
    if (_startMs != null && last != null) {
      final passed = now.difference(last).inMilliseconds;
      final most = (passed < 0 ? 0 : passed * speed) + slackMs;
      if (ms < _endMs || ms - _endMs > most) stop();
    }
    _startMs ??= ms;
    _endMs = ms;
    _at = now;
  }

  /// The running stretch ends at the last reported position.
  void stop() {
    final running = _running;
    if (running != null) _ended = joinPlayed([..._ended, running]);
    _startMs = null;
  }

  PlayedSpan? get _running {
    final start = _startMs;
    return start == null || start >= _endMs ? null : PlayedSpan(start, _endMs);
  }

  /// What is to be stored: the ended stretches, and the running one from its
  /// start.
  List<PlayedSpan> get unsaved => [..._ended, ?_running];

  /// [stored], an earlier [unsaved], is stored.
  void saved(List<PlayedSpan> stored) {
    if (_ended.isEmpty || stored.isEmpty) return;
    _ended = [
      for (final s in _ended)
        if (!stored.any((t) => t.startMs <= s.startMs && t.endMs >= s.endMs)) s,
    ];
  }
}
