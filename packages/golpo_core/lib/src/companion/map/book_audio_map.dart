/// The maps of all audio files of a book: from a word to its time.
library;

import 'dart:typed_data';

import 'audio_text_map.dart';
import 'map_word_range.dart';

/// Whether a word of the text is in the audio.
enum MapTimeState {
  /// The word is read at [MapTime.ms].
  read,

  /// The word is not read. [MapTime.ms] is where the audio goes on after it,
  /// or, at the end of the book, where the last word read ends.
  notRead,

  /// The part of the audio where it would be was not listened to.
  notMapped,
}

/// The answer to "when is this word read?".
final class MapTime {
  /// A time; see the fields.
  const MapTime(this.state, [this.file, this.ms]);

  /// Whether the word is read.
  final MapTimeState state;

  /// The audio file, from 0; null for [MapTimeState.notMapped].
  final int? file;

  /// The time in the file; null for [MapTimeState.notMapped].
  final int? ms;

  @override
  bool operator ==(Object other) =>
      other is MapTime &&
      other.state == state &&
      other.file == file &&
      other.ms == ms;

  @override
  int get hashCode => Object.hash(state, file, ms);

  @override
  String toString() => 'MapTime(${state.name}, file $file, $ms ms)';
}

/// Sound from [fromMs] to [toMs] of audio file [file] without text.
typedef SoundGap = ({int file, int fromMs, int toMs});

/// Text that is not read; the audio passes over it at [ms] of file [file].
typedef TextGap = ({WordRange words, int file, int ms});

/// The maps of a book's audio files, in the order of the book.
final class BookAudioMap {
  /// [files] has one entry per audio file, null where there is no map. Throws
  /// an [ArgumentError] when they do not belong together: made for texts of
  /// different length, or with words that do not rise from file to file.
  BookAudioMap(List<AudioTextMap?> files) : files = List.unmodifiable(files) {
    var last = 0;
    var unknown = false;
    for (var f = 0; f < files.length; f++) {
      final map = files[f];
      if (map == null) {
        unknown = true;
        continue;
      }
      if (textWords != 0 && map.textWords != textWords) {
        throw ArgumentError('maps of different texts');
      }
      textWords = map.textWords;
      for (var z = 0; z < map.zoneCount; z++) {
        final words = map.wordsOf(z);
        if (words == null) {
          unknown = unknown || map.stateOf(z) == MapState.notMapped;
          continue;
        }
        if (words.first <= last) throw ArgumentError('words do not rise');
        _runs.add((words: words, file: f, zone: z, unknownBefore: unknown));
        last = words.last;
        unknown = false;
      }
    }
    _unknownAfter = unknown;
    _firsts = Int32List.fromList([for (final r in _runs) r.words.first]);
  }

  /// One per audio file, null where there is no map.
  final List<AudioTextMap?> files;

  /// Words of the text; 0 when there is no map at all.
  int textWords = 0;

  final List<({WordRange words, int file, int zone, bool unknownBefore})>
  _runs = [];
  late final bool _unknownAfter;
  late final Int32List _firsts;

  /// Whether every file was listened to from start to end.
  bool get isComplete => files.every((f) => f != null && f.isComplete);

  /// The place in the text at [ms] of audio file [file].
  MapPlace placeAt(int file, int ms) =>
      (file < 0 || file >= files.length ? null : files[file])?.placeAt(ms) ??
      const MapPlace(MapState.notMapped, 0, null);

  /// When [word] is read. Words outside the text are [MapTimeState.notMapped].
  MapTime timeOf(int word) {
    if (word < 1 || word > textWords || _runs.isEmpty) {
      return const MapTime(MapTimeState.notMapped);
    }
    // The first run that starts after [word].
    var lo = 0;
    var hi = _runs.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_firsts[mid] > word) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    if (lo > 0 && word <= _runs[lo - 1].words.last) {
      final run = _runs[lo - 1];
      final ms = files[run.file]!.timeIn(run.zone, word);
      return MapTime(MapTimeState.read, run.file, ms);
    }
    if (lo == _runs.length) {
      if (_unknownAfter) return const MapTime(MapTimeState.notMapped);
      final run = _runs.last;
      return MapTime(
        MapTimeState.notRead,
        run.file,
        files[run.file]!.endOf(run.zone),
      );
    }
    if (_runs[lo].unknownBefore) return const MapTime(MapTimeState.notMapped);
    return _startOf(lo, MapTimeState.notRead);
  }

  MapTime _startOf(int run, MapTimeState state) {
    final r = _runs[run];
    return MapTime(state, r.file, files[r.file]!.timeIn(r.zone, r.words.first));
  }

  /// Every passage that only the audio has.
  List<SoundGap> get soundGaps => [
    for (final (f, map) in files.indexed)
      if (map != null)
        for (var z = 0; z < map.zoneCount; z++)
          if (map.stateOf(z) == MapState.notInText)
            (file: f, fromMs: map.startOf(z), toMs: map.endOf(z)),
  ];

  /// Every passage of [mapGapWords] words or more that only the text has.
  List<TextGap> get textGaps {
    final gaps = <TextGap>[];
    for (var r = 0; r <= _runs.length; r++) {
      if (_runs.isEmpty) break;
      final end = r == _runs.length;
      if (end ? _unknownAfter : _runs[r].unknownBefore) continue;
      final first = r == 0 ? 1 : _runs[r - 1].words.last + 1;
      final last = end ? textWords : _runs[r].words.first - 1;
      if (last - first + 1 < mapGapWords) continue;
      final at = timeOf(first);
      gaps.add((words: (first: first, last: last), file: at.file!, ms: at.ms!));
    }
    return gaps;
  }

  @override
  String toString() =>
      'BookAudioMap(${files.length} files, ${_runs.length} runs)';
}
