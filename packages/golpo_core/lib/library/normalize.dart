/// Title normalisation for search and sorting.
library;

const _folds = <String, String>{
  'àáâãäåāăąǎ': 'a',
  'çćĉċč': 'c',
  'ďđ': 'd',
  'èéêëēĕėęě': 'e',
  'ĝğġģ': 'g',
  'ĥħ': 'h',
  'ìíîïĩīĭįı': 'i',
  'ĵ': 'j',
  'ķ': 'k',
  'ĺļľŀł': 'l',
  'ñńņňŉ': 'n',
  'òóôõöøōŏőǒ': 'o',
  'ŕŗř': 'r',
  'śŝşš': 's',
  'ţťŧ': 't',
  'ùúûüũūŭůűųǔ': 'u',
  'ŵ': 'w',
  'ýÿŷ': 'y',
  'źżž': 'z',
  'ß': 'ss',
  'æ': 'ae',
  'œ': 'oe',
};

final Map<int, String> _foldTable = {
  for (final entry in _folds.entries)
    for (final rune in entry.key.runes) rune: entry.value,
};

final RegExp _combiningMarks = RegExp('[̀-ͯ]');
final RegExp _whitespace = RegExp(r'\s+');

/// Normalises [title] for the `titleNormalized` column: lower-cased, Latin
/// diacritics removed (precomposed letters via a fold table, combining marks
/// dropped), runs of whitespace collapsed to one space, and trimmed.
/// Non-Latin scripts are only lower-cased.
String normalizeTitle(String title) {
  final out = StringBuffer();
  for (final rune in title.toLowerCase().runes) {
    out.write(_foldTable[rune] ?? String.fromCharCode(rune));
  }
  return out
      .toString()
      .replaceAll(_combiningMarks, '')
      .replaceAll(_whitespace, ' ')
      .trim();
}
