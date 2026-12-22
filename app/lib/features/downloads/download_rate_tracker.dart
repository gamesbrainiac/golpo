import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_policy.dart';
import 'package:golpo_core/golpo_core.dart';

/// Measures each active download's speed and says how long it has left.
///
/// The rate is an exponential moving average of the speed between samples
/// ([DownloadsPolicy.rateSmoothing]). No estimate is given ("Calculating")
/// until [DownloadsPolicy.minMeasuredForEstimate] of transfer was measured,
/// or when the rate is not usable (zero, negative or not a number). A pause,
/// a wait or a restart from zero starts the measurement again.
final class DownloadRateTracker {
  final _tracks = <String, _Track>{};

  /// Takes one snapshot of [item]. Call it for every snapshot, including the
  /// ones the tab does not draw.
  void observe(DownloadItem item) {
    if (item.entry.state != DownloadEntryState.active) {
      _tracks.remove(item.id);
      return;
    }
    final at = item.sampledAt;
    final track = _tracks[item.id];
    if (track == null || item.bytesDone < track.lastBytes) {
      _tracks[item.id] = _Track(at, item.bytesDone);
      return;
    }
    final span = at.difference(track.lastAt);
    if (span < DownloadsPolicy.minSampleSpan) return;
    final seconds = span.inMicroseconds / Duration.microsecondsPerSecond;
    final instant = (item.bytesDone - track.lastBytes) / seconds;
    final old = track.rate;
    track.rate = old == null
        ? instant
        : DownloadsPolicy.rateSmoothing * instant +
              (1 - DownloadsPolicy.rateSmoothing) * old;
    track
      ..lastAt = at
      ..lastBytes = item.bytesDone;
  }

  /// Time left of [item], or null while it is still being calculated.
  Duration? remaining(DownloadItem item) {
    final track = _tracks[item.id];
    if (track == null) return null;
    if (track.lastAt.difference(track.firstAt) <
        DownloadsPolicy.minMeasuredForEstimate) {
      return null;
    }
    final rate = track.rate;
    if (rate == null || !rate.isFinite || rate <= 0) return null;
    final left = item.totalBytes - item.bytesDone;
    if (left <= 0) return Duration.zero;
    return Duration(seconds: (left / rate).ceil());
  }

  /// Forgets entries that are no longer in [ids].
  void retainOnly(Set<String> ids) =>
      _tracks.removeWhere((id, _) => !ids.contains(id));
}

final class _Track {
  _Track(this.firstAt, this.lastBytes) : lastAt = firstAt;

  final DateTime firstAt;
  DateTime lastAt;
  int lastBytes;
  double? rate;
}
