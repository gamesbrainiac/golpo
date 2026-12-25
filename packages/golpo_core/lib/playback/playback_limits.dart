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

  /// The longest title, chapter or author text (in UTF-16 units) published
  /// to the platform media session. Android's notification truncates what
  /// it draws; this only keeps a pathological value (a pasted paragraph)
  /// from being sent through every state update. Cut text ends with "…".
  static const mediaSessionTextLimit = 120;

  /// The title shown when a book has none, or only a file name or a URL.
  static const untitledBookTitle = 'Untitled book';
}
