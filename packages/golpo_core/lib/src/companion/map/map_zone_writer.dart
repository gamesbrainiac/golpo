/// Writes the zones of one audio file from left to right.
library;

import 'audio_text_map.dart';

/// Takes words and gaps in the order of time and keeps what an [AudioTextMap]
/// promises, whatever times come in: zones without holes, words and times that
/// rise, and no more points than needed.
final class MapZoneWriter {
  /// A writer for a file of [durationMs]; words up to [lastWord] were read in
  /// files before it.
  MapZoneWriter({
    required this.durationMs,
    required this.textWords,
    required this.lastWord,
  });

  /// Length of the file.
  final int durationMs;

  /// Words of the text.
  final int textWords;

  /// The last word written.
  int lastWord;

  final List<MapZone> _zones = [];
  var _end = 0; // of the last zone

  // The run being written: every word with its time.
  final List<int> _ms = [];
  final List<int> _words = [];

  /// [word] starts at [ms].
  void word(int word, int ms) {
    if (word <= lastWord) return;
    final least = _ms.isEmpty ? _end : _ms.last;
    final time = ms < least ? least : ms;
    if (time >= durationMs) return;
    _ms.add(time);
    _words.add(word);
    lastWord = word;
  }

  /// The words written since the last zone are read until [ms].
  void endRun(int ms) {
    if (_ms.isEmpty) return;
    final to = ms > _ms.last ? ms : _ms.last + 1;
    _zones.add(MapZone(MapState.read, to, _thinned()));
    _end = to;
    _ms.clear();
    _words.clear();
  }

  /// Up to [ms] there is sound that the text does not have.
  void gapTo(int ms) => _fill(MapState.notInText, ms);

  /// Up to [ms] nobody listened.
  void skipTo(int ms) => _fill(MapState.notMapped, ms);

  void _fill(MapState state, int ms) {
    if (ms <= _end) return;
    if (_zones.isNotEmpty && _zones.last.state == state) _zones.removeLast();
    _zones.add(MapZone(state, ms));
    _end = ms;
  }

  /// The map; what comes after the last zone was not listened to.
  AudioTextMap finish() {
    skipTo(durationMs);
    return AudioTextMap(
      durationMs: durationMs,
      textWords: textWords,
      zones: _zones,
    );
  }

  /// The points from which every word of the run is found again to within
  /// [mapToleranceMs]: from one point on, the next is the last word to which
  /// a straight line passes all words between closely enough.
  List<int> _thinned() {
    final points = [_ms[0], _words[0]];
    // Half a millisecond is lost by rounding.
    const tolerance = mapToleranceMs - 1;
    var from = 0;
    var low = double.negativeInfinity;
    var high = double.infinity;
    for (var k = 1; k < _ms.length; k++) {
      var slope = (_ms[k] - _ms[from]) / (_words[k] - _words[from]);
      if (slope < low || slope > high) {
        from = k - 1;
        points
          ..add(_ms[from])
          ..add(_words[from]);
        low = double.negativeInfinity;
        high = double.infinity;
        slope = (_ms[k] - _ms[from]) / (_words[k] - _words[from]);
      }
      final words = _words[k] - _words[from];
      final least = slope - tolerance / words;
      final most = slope + tolerance / words;
      if (least > low) low = least;
      if (most < high) high = most;
    }
    if (_ms.length > 1) {
      points
        ..add(_ms.last)
        ..add(_words.last);
    }
    return points;
  }
}
