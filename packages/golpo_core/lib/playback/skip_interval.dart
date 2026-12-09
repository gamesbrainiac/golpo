/// The skip back and skip forward intervals: defaults and allowed values.
library;

/// How far skip back moves unless the user chose another interval.
const Duration defaultSkipBack = Duration(seconds: 15);

/// How far skip forward moves unless the user chose another interval.
const Duration defaultSkipForward = Duration(seconds: 30);

/// The intervals a user can choose for either direction, in seconds.
///
/// The spec names no values, so this is a fixed list (a picker, not a free
/// field): it contains the defaults (15 and 30) and the values the spec's
/// scenarios use (20, 45). Both directions share the list, so the settings
/// screen and the media controls offer the same choices.
const List<int> allowedSkipSeconds = [5, 10, 15, 20, 30, 45, 60, 90];

/// Whether [interval] is one of [allowedSkipSeconds].
bool isAllowedSkipInterval(Duration interval) =>
    interval.inMicroseconds % Duration.microsecondsPerSecond == 0 &&
    allowedSkipSeconds.contains(interval.inSeconds);

/// Returns [interval] when it is allowed, else throws [ArgumentError].
Duration checkSkipInterval(Duration interval) {
  if (!isAllowedSkipInterval(interval)) {
    throw ArgumentError.value(
      interval,
      'interval',
      'must be one of $allowedSkipSeconds seconds',
    );
  }
  return interval;
}
