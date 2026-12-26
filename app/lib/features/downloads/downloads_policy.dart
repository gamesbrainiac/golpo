/// The numbers of the Downloads tab (task 3.19 of add-search-and-downloads;
/// design D15). Kept here so the tests and the code name one value.
library;

abstract final class DownloadsPolicy {
  /// Longest time between two visible progress updates: the design's "2
  /// updates per second" (D15, spec "Progress updates are throttled").
  static const progressInterval = Duration(milliseconds: 500);

  /// How long the system lets one Live Activity live (iOS: 8 hours). The
  /// bridge ends it a little before and asks for a new one (task 3.32).
  static const liveActivityLifetime = Duration(hours: 8);

  /// How long before [liveActivityLifetime] a foreground app renews the
  /// Live Activity instead of letting the system end it.
  static const liveActivityRenewMargin = Duration(minutes: 15);

  /// A Live Activity of a download whose size is not known changes at every
  /// step of this many bytes (a known size changes at every percent).
  static const liveActivityUnknownSizeStep = 10 * 1024 * 1024;

  /// Transfer time that must be measured before a time left is shown (spec
  /// "Time left is not guessed early").
  static const minMeasuredForEstimate = Duration(seconds: 10);

  /// Weight of the newest rate sample in the smoothed rate (exponential
  /// moving average); the rest is the previous smoothed rate.
  static const rateSmoothing = 0.3;

  /// Samples closer together than this are folded into the next one, so a
  /// burst of events does not produce a wild instant rate.
  static const minSampleSpan = Duration(milliseconds: 250);

  /// Progress is spoken at every step of this many percent (spec "Progress
  /// is not noisy").
  static const announceStepPercent = 25;

  /// Most characters of a plugin- or book-supplied title or source name the
  /// row keeps (the rest is cut with an ellipsis, as plain text).
  static const maxTextChars = 200;

  /// Most characters of a plugin-supplied message a needs-attention row
  /// shows (spec "Needs attention fixes"; the rest is cut with an ellipsis).
  static const maxPluginMessageChars = 200;

  /// How often free space is read again while at least one entry waits for
  /// storage (task 3.41): often enough that freed space is noticed within a
  /// quarter of a minute, rare enough to cost nothing (one volume read). The
  /// timer exists only while such an entry does.
  static const storageRecheckInterval = Duration(seconds: 15);

  /// Finished titles closer together than this are one burst (task 3.29):
  /// one group summary counts them and only the first makes a sound. A
  /// finish after a longer quiet starts a new burst ("a few minutes").
  static const finishedBurstWindow = Duration(minutes: 10);

  /// A needs-attention notification of one plugin alerts at most once in
  /// this time; entries that join it meanwhile update it silently.
  static const attentionQuietWindow = Duration(minutes: 10);

  /// Most titles a grouped notification lists; the rest are counted.
  static const maxNotificationLines = 5;

  /// Bytes in a megabyte as the row shows sizes (decimal, as stores quote).
  static const bytesPerMegabyte = 1000000;
}
