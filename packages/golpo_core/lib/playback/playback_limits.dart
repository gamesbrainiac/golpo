/// Every limit of the playback engine that is a policy choice rather than
/// mechanics, in one place (add-playback task 1.12), so none is written
/// inline in the engine.
library;

/// Limits of the playback engine.
abstract final class PlaybackLimits {
  /// How long a wait for a file that is still downloading
  /// (`PlaybackStatus.waiting`) may pass without any report from the book
  /// source (a completed file, or progress) before the player shows it as
  /// stalled and offers to keep waiting or stop. The spec's scenario
  /// "Offline while waiting" names 30 seconds.
  static const waitingStallTimeout = Duration(seconds: 30);

  /// How far the stored length of a file may differ between the source a
  /// book plays from and the one `PlaybackEngine.replaceSource` moves it to
  /// (the staged download and the library copy are the same file, but the
  /// two may read its length with different precision). Anything more means
  /// the files differ and the move is refused.
  static const relocationDurationTolerance = Duration(seconds: 1);
}
