/// Query normalisation for unified search (pure Dart).
library;

/// The longest query, in characters, that is sent to any source.
const int maxQueryLength = 200;

/// The fewest characters a normalised query needs before any source is asked.
const int minQueryLength = 2;

/// Normalises [raw]: trims, collapses every internal run of whitespace to one
/// space, then caps the result at [maxQueryLength] characters.
///
/// Case is kept (the spec asks only for trim and collapse; sources match
/// case-insensitively themselves).
///
/// A "character" here is a Unicode code point, extended so that a base
/// character is never separated from the combining marks, variation selectors,
/// emoji modifiers or zero-width-joiner sequences that follow it. This
/// approximates user-perceived characters without `package:characters`, which
/// `golpo_core` does not depend on. Truncation never splits a surrogate pair
/// or such a cluster.
String normalizeQuery(String raw) {
  final collapsed = raw.trim().replaceAll(_whitespace, ' ');
  return _truncate(collapsed, maxQueryLength);
}

/// The fewest letters a query needs before plugins are asked by themselves
/// (without the user pressing Search).
const int minPluginQueryLetters = 3;

/// The number of characters in [text] (clusters as described on
/// [normalizeQuery]).
int queryLength(String text) => _clusters(text).length;

/// Whether [normalized] is long enough to be queried.
bool isQueryable(String normalized) =>
    queryLength(normalized) >= minQueryLength;

/// The letters of [text] as a person counts them: spaces do not count, and a
/// letter with its marks is one (the vowel signs of Bengali or Arabic, a
/// composed Hangul syllable, a flag of two code points). It is kept apart
/// from [queryLength], whose clusters also decide where a long query is cut
/// and so must stay within the plugin host's own limit.
int queryLetters(String text) {
  var count = 0;
  var joined = false;
  var openFlag = false;
  for (final rune in text.runes) {
    final character = String.fromCharCode(rune);
    if (_whitespace.hasMatch(character)) {
      joined = openFlag = false;
      continue;
    }
    if (_extends(rune) ||
        _mark.hasMatch(character) ||
        (rune >= 0x1160 && rune <= 0x11FF)) {
      if (count == 0) count = 1;
      joined = rune == 0x200D;
      continue;
    }
    if (joined) {
      joined = false;
      continue;
    }
    if (rune >= 0x1F1E6 && rune <= 0x1F1FF) {
      openFlag = !openFlag;
      if (openFlag) count++;
      continue;
    }
    openFlag = false;
    count++;
  }
  return count;
}

/// Whether plugins are asked for [normalized] when the typing stops; a
/// shorter query asks them only when the user presses Search.
bool asksPluginsByItself(String normalized) =>
    isQueryable(normalized) &&
    queryLetters(normalized) >= minPluginQueryLetters;

final RegExp _mark = RegExp(r'\p{M}', unicode: true);

final RegExp _whitespace = RegExp(r'[\s ​﻿]+');

String _truncate(String text, int max) {
  final clusters = _clusters(text);
  if (clusters.length <= max) return text;
  return clusters.take(max).join().trimRight();
}

bool _extends(int rune) =>
    (rune >= 0x0300 && rune <= 0x036F) ||
    (rune >= 0x1AB0 && rune <= 0x1AFF) ||
    (rune >= 0x1DC0 && rune <= 0x1DFF) ||
    (rune >= 0x20D0 && rune <= 0x20FF) ||
    (rune >= 0xFE00 && rune <= 0xFE0F) ||
    (rune >= 0xFE20 && rune <= 0xFE2F) ||
    (rune >= 0x1F3FB && rune <= 0x1F3FF) ||
    (rune >= 0xE0020 && rune <= 0xE007F) ||
    rune == 0x200C ||
    rune == 0x200D;

List<String> _clusters(String text) {
  final out = <String>[];
  final buffer = StringBuffer();
  var joiner = false;
  var started = false;
  for (final rune in text.runes) {
    if (started && (_extends(rune) || joiner)) {
      buffer.writeCharCode(rune);
      joiner = rune == 0x200D;
      continue;
    }
    if (started) out.add(buffer.toString());
    buffer
      ..clear()
      ..writeCharCode(rune);
    started = true;
    joiner = false;
  }
  if (started) out.add(buffer.toString());
  return out;
}
