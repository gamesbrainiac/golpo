/// The map of one audio file: which word of the text is spoken when.
///
/// The file is divided into zones without holes: what is read from the text,
/// sound that the text does not have, and what nobody listened to yet. A zone
/// that is read holds points (time, word) rising on both sides; between two
/// points the words are spread evenly, which puts no word that was heard off by more than
/// [mapToleranceMs].
///
/// Words are counted over the whole text, 1-based (see `mapWordSpace`). All
/// look-ups are binary searches.
library;

import 'dart:typed_data';

import 'map_word_range.dart';

/// How far thinning may move a word.
const int mapToleranceMs = 50;

/// Fewer words than this that only one side has are not a gap, but the
/// recogniser's own slips.
const int mapGapWords = 8;

/// What is heard at a time.
enum MapState {
  /// The text is being read.
  read,

  /// The narrator says something that the text does not have.
  notInText,

  /// This part was not listened to, so nothing is known.
  notMapped,
}

/// The answer to "where in the text is this time?".
final class MapPlace {
  /// A place; see the fields.
  const MapPlace(this.state, this.word, this.untilMs);

  /// Whether the text is being read.
  final MapState state;

  /// The word being read. In the other states the last word of this file read
  /// before, or 0 when there is none.
  final int word;

  /// When this changes: the next word starts, or another state begins. Null
  /// when nothing changes any more in this file.
  final int? untilMs;

  @override
  bool operator ==(Object other) =>
      other is MapPlace &&
      other.state == state &&
      other.word == word &&
      other.untilMs == untilMs;

  @override
  int get hashCode => Object.hash(state, word, untilMs);

  @override
  String toString() => 'MapPlace(${state.name}, $word, until $untilMs)';
}

/// One zone of a file, as it is given to [AudioTextMap.new].
final class MapZone {
  /// A zone up to [toMs]; [points] are `[ms, word, ms, word, ...]` and belong
  /// to [MapState.read] only.
  const MapZone(this.state, this.toMs, [this.points = const []]);

  /// What is heard in the zone.
  final MapState state;

  /// Its end (not included); it starts where the one before ends.
  final int toMs;

  /// Times and words, flat.
  final List<int> points;
}

/// See the library comment. Immutable.
final class AudioTextMap {
  /// A map of a file of [durationMs] to a text of [textWords] words. Throws an
  /// [ArgumentError] unless the [zones] cover the file exactly, in order, and
  /// their points rise.
  factory AudioTextMap({
    required int durationMs,
    required int textWords,
    required List<MapZone> zones,
  }) {
    final states = Uint8List(zones.length);
    final ends = Int32List(zones.length);
    final firstPoint = Int32List(zones.length + 1);
    final points = zones.fold(0, (n, z) => n + z.points.length ~/ 2);
    final ms = Int32List(points);
    final words = Int32List(points);
    var at = 0;
    var start = 0;
    var word = 0;
    void check(bool ok, String what) {
      if (!ok) throw ArgumentError('map zones: $what');
    }

    check(durationMs >= 0 && durationMs <= 0x7fffffff, 'duration');
    check(textWords >= 0 && textWords <= 0x7fffffff, 'words');
    for (var z = 0; z < zones.length; z++) {
      final zone = zones[z];
      check(zone.toMs > start && zone.toMs <= durationMs, 'end of a zone');
      check(zone.points.length.isEven, 'half a point');
      check(
        zone.points.isEmpty == (zone.state != MapState.read),
        'points where nothing is read',
      );
      states[z] = zone.state.index;
      ends[z] = zone.toMs;
      var time = start;
      for (var p = 0; p < zone.points.length; p += 2) {
        final t = zone.points[p];
        final w = zone.points[p + 1];
        check(t >= time && t < zone.toMs, 'time of a point');
        check(w > word && w <= textWords, 'word of a point');
        ms[at] = time = t;
        words[at++] = word = w;
      }
      firstPoint[z + 1] = at;
      start = zone.toMs;
    }
    check(start == durationMs, 'the file is not covered');
    return AudioTextMap._(
      durationMs,
      textWords,
      states,
      ends,
      firstPoint,
      ms,
      words,
    );
  }

  AudioTextMap._(
    this.durationMs,
    this.textWords,
    this._states,
    this._ends,
    this._firstPoint,
    this._ms,
    this._words,
  );

  /// Length of the audio file.
  final int durationMs;

  /// Words of the whole text.
  final int textWords;

  final Uint8List _states;
  final Int32List _ends;
  final Int32List _firstPoint; // one more than there are zones
  final Int32List _ms;
  final Int32List _words;

  /// Number of zones.
  int get zoneCount => _states.length;

  /// Number of points kept.
  int get pointCount => _ms.length;

  /// What is heard in zone [zone].
  MapState stateOf(int zone) => MapState.values[_states[zone]];

  /// Where zone [zone] starts.
  int startOf(int zone) => zone == 0 ? 0 : _ends[zone - 1];

  /// Where zone [zone] ends (not included).
  int endOf(int zone) => _ends[zone];

  /// The words read in zone [zone], or null when nothing is read there.
  WordRange? wordsOf(int zone) => stateOf(zone) != MapState.read
      ? null
      : (
          first: _words[_firstPoint[zone]],
          last: _words[_firstPoint[zone + 1] - 1],
        );

  /// The points of zone [zone] as `[ms, word, ...]`.
  List<int> pointsOf(int zone) => [
    for (var p = _firstPoint[zone]; p < _firstPoint[zone + 1]; p++) ...[
      _ms[p],
      _words[p],
    ],
  ];

  /// Whether the whole file was listened to.
  bool get isComplete => !_states.contains(MapState.notMapped.index);

  /// The place in the text at [ms]. Times before the start and after the end
  /// count as the first and the last moment of the file.
  MapPlace placeAt(int ms) {
    if (zoneCount == 0) return const MapPlace(MapState.notMapped, 0, null);
    final t = ms.clamp(0, durationMs - 1);
    final zone = _zoneAt(t);
    final state = stateOf(zone);
    final end = zone + 1 < zoneCount ? _ends[zone] : null;
    if (state != MapState.read) {
      final p = _firstPoint[zone] - 1;
      return MapPlace(state, p < 0 ? 0 : _words[p], end);
    }
    final word = _wordIn(zone, t);
    return MapPlace(
      state,
      word,
      word < _words[_firstPoint[zone + 1] - 1] ? _timeIn(zone, word + 1) : end,
    );
  }

  /// When the place leaves [words] (a sentence, a block) after [ms], where it
  /// is at [ms]: the one moment to set a timer for. When the place at [ms] is
  /// not in [words], the next change of [placeAt]. Null when nothing changes
  /// any more in this file.
  int? leaves(WordRange words, int ms) {
    final place = placeAt(ms);
    if (place.state != MapState.read ||
        place.word < words.first ||
        place.word > words.last) {
      return place.untilMs;
    }
    var zone = _zoneAt(ms.clamp(0, durationMs - 1));
    while (true) {
      if (_words[_firstPoint[zone + 1] - 1] > words.last) {
        return _timeIn(zone, words.last + 1);
      }
      if (zone + 1 == zoneCount) return null;
      final next = zone + 1;
      // Some words of the sentence were passed over, and it goes on.
      if (stateOf(next) != MapState.read ||
          _words[_firstPoint[next]] > words.last) {
        return _ends[zone];
      }
      zone = next;
    }
  }

  /// The start of [word], which must be one of [wordsOf] [zone].
  int timeIn(int zone, int word) {
    final range = wordsOf(zone);
    if (range == null || word < range.first || word > range.last) {
      throw RangeError.value(word, 'word', 'not read in zone $zone');
    }
    return _timeIn(zone, word);
  }

  int _zoneAt(int ms) {
    var lo = 0;
    var hi = zoneCount - 1;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_ends[mid] > ms) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    return lo;
  }

  // The last point of zone [zone] whose entry in [of] is at most [value], or
  // its first point.
  int _pointAt(int zone, Int32List of, int value) {
    var lo = _firstPoint[zone];
    var hi = _firstPoint[zone + 1] - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (of[mid] <= value) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  int _timeIn(int zone, int word) {
    final p = _pointAt(zone, _words, word);
    return p + 1 == _firstPoint[zone + 1] ? _ms[p] : _between(p, word);
  }

  // The time of [word] between points [p] and [p] + 1, rounded.
  int _between(int p, int word) {
    final words = _words[p + 1] - _words[p];
    return _ms[p] +
        ((_ms[p + 1] - _ms[p]) * (word - _words[p]) * 2 + words) ~/ (2 * words);
  }

  int _wordIn(int zone, int ms) {
    final p = _pointAt(zone, _ms, ms);
    if (p + 1 == _firstPoint[zone + 1] || ms < _ms[p]) return _words[p];
    // The last word that starts at or before [ms]. The estimate is off by one
    // at most, for the rounding in [_between].
    final time = _ms[p + 1] - _ms[p];
    var word = _words[p] + (ms - _ms[p]) * (_words[p + 1] - _words[p]) ~/ time;
    while (word + 1 < _words[p + 1] && _between(p, word + 1) <= ms) {
      word++;
    }
    while (word > _words[p] && _between(p, word) > ms) {
      word--;
    }
    return word;
  }

  @override
  String toString() =>
      'AudioTextMap($durationMs ms, $zoneCount zones, $pointCount points)';
}
