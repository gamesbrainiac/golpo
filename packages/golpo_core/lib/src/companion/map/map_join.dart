/// Putting maps of different runs of the work together.
library;

import 'audio_text_map.dart';

/// One map for each audio file: the one of [done] where there is one, else the
/// one of [fresh].
///
/// The words heard of a file go when its map is done, so a later run compares
/// its files without them, and at the border it can place a few words that the
/// done neighbour has already. Words must rise from file to file, so a [fresh]
/// map gives up every word up to the last one of the done files before it and
/// from the first one of the done files after it; there its sound counts as
/// not in the text. Without this both files would be made again and again.
///
/// The maps of each list must rise among themselves.
List<AudioTextMap?> joinMaps(
  List<AudioTextMap?> done,
  List<AudioTextMap?> fresh,
) {
  final before = List.filled(done.length, 0);
  final after = List<int?>.filled(done.length, null);
  var last = 0;
  for (var f = 0; f < done.length; f++) {
    before[f] = last;
    last = lastWordOf(done[f]) ?? last;
  }
  int? first;
  for (var f = done.length - 1; f >= 0; f--) {
    after[f] = first;
    first = firstWordOf(done[f]) ?? first;
  }
  return [
    for (var f = 0; f < done.length; f++)
      done[f] ??
          switch (fresh[f]) {
            null => null,
            final map => _between(map, before[f], after[f]),
          },
  ];
}

/// The first word read in [map], or null.
int? firstWordOf(AudioTextMap? map) {
  for (var z = 0; z < (map?.zoneCount ?? 0); z++) {
    if (map!.wordsOf(z) case final words?) return words.first;
  }
  return null;
}

/// The last word read in [map], or null.
int? lastWordOf(AudioTextMap? map) {
  for (var z = (map?.zoneCount ?? 0) - 1; z >= 0; z--) {
    if (map!.wordsOf(z) case final words?) return words.last;
  }
  return null;
}

/// [map] with the words after [low] and before [high] only.
AudioTextMap _between(AudioTextMap map, int low, int? high) {
  final top = high ?? map.textWords + 1;
  if ((firstWordOf(map) ?? top) > low && (lastWordOf(map) ?? 0) < top) {
    return map;
  }
  final zones = <MapZone>[];
  void add(MapZone zone) {
    final start = zones.isEmpty ? 0 : zones.last.toMs;
    if (zone.toMs <= start) return;
    if (zone.state != MapState.read &&
        zones.isNotEmpty &&
        zones.last.state == zone.state) {
      zones.removeLast();
    }
    zones.add(zone);
  }

  for (var z = 0; z < map.zoneCount; z++) {
    final words = map.wordsOf(z);
    final end = map.endOf(z);
    if (words == null) {
      add(MapZone(map.stateOf(z), end));
      continue;
    }
    final first = words.first > low ? words.first : low + 1;
    final last = words.last < top ? words.last : top - 1;
    if (first > last) {
      add(MapZone(MapState.notInText, end));
      continue;
    }
    final points = map.pointsOf(z);
    final from = map.timeIn(z, first);
    final to = map.timeIn(z, last);
    if (first > words.first) add(MapZone(MapState.notInText, from));
    final next = last < words.last ? map.timeIn(z, last + 1) : end;
    add(
      // A zone ends after its last point, also where two words share a time.
      MapZone(MapState.read, next > to ? next : to + 1, [
        from,
        first,
        for (var p = 0; p < points.length; p += 2)
          if (points[p + 1] > first && points[p + 1] < last) ...[
            points[p],
            points[p + 1],
          ],
        if (last > first) ...[to, last],
      ]),
    );
    if (last < words.last) add(MapZone(MapState.notInText, end));
  }
  return AudioTextMap(
    durationMs: map.durationMs,
    textWords: map.textWords,
    zones: zones,
  );
}
