/// Reads the names a model found in a chapter, and keeps only those that the
/// text really has (add-book-summaries design D20, "Reading the answer" and
/// "The check"). Nothing here is thrown or logged with a name in it.
library;

import 'name_query.dart';
import 'summary_store.dart' show SummaryKind;

/// One line of an answer: a person or a place.
typedef FoundName = ({SummaryKind kind, List<String> names, String? line});

final _entry = RegExp(
  r'^[^\p{L}]*(PERSON|PLACE)[\s*_"“”]*[|:](.*)$',
  unicode: true,
  caseSensitive: false,
);

final _hyphen = RegExp(r'^[\s*"“”`]*[-–—][\s*"“”`]*$');

final _letter = RegExp(r'\p{L}', unicode: true);

final _letterOrDigit = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// The names in [answer] that stay when they are checked against [paragraphs],
/// the text that was sent. Empty when there are none, null when the answer
/// cannot be read.
List<FoundName>? readNames(String answer, List<String> paragraphs) {
  final found = <FoundName>[];
  var isReadable = false;
  for (final line in answer.split(RegExp(r'[\r\n]+'))) {
    if (_hyphen.hasMatch(line)) isReadable = true;
    final match = _entry.firstMatch(line);
    if (match == null) continue;
    isReadable = true;
    final kind = match[1]!.toUpperCase() == 'PLACE'
        ? SummaryKind.place
        : SummaryKind.character;
    final parts = match[2]!.split('|');
    final keys = <String>{};
    final names = [
      for (final part in parts.first.split(';'))
        if (_trimName(part) case final name
            when isNameIn(name, paragraphs) && keys.add(NameQuery(name).key))
          name,
    ];
    if (names.isEmpty) continue;
    final said = parts.length > 1 ? trimLine(parts[1]) : null;
    final first = NameQuery(names.first).key;
    final at = found.indexWhere(
      (f) => f.kind == kind && NameQuery(f.names.first).key == first,
    );
    if (at < 0) {
      found.add((kind: kind, names: names, line: said));
      continue;
    }
    // The model repeats itself. Two people of one name could not be told apart
    // in the list either.
    final before = found[at];
    final known = {for (final n in before.names) NameQuery(n).key};
    found[at] = (
      kind: kind,
      names: [
        ...before.names,
        for (final n in names)
          if (known.add(NameQuery(n).key)) n,
      ],
      line: before.line ?? said,
    );
  }
  return isReadable ? found : null;
}

const _quotes = '"“”„«»‹›‘’\'「」『』';

final _around = RegExp('^[\\s*_`$_quotes]+|[\\s*_`$_quotes]+\$');

String _trimName(String text) => text.replaceAll(_around, '');

/// What a model says about an entry, without decoration; null when it says
/// nothing.
String? trimLine(String text) {
  var line = text.replaceAll(RegExp(r'^[\s*`]+|[\s*`]+$'), '');
  if (line.length > 1 &&
      _quotes.contains(line[0]) &&
      _quotes.contains(line[line.length - 1]) &&
      !line.substring(1, line.length - 1).contains(RegExp('[$_quotes]'))) {
    line = line.substring(1, line.length - 1).trim();
  }
  return line.contains(_letter) ? line : null;
}

/// Whether [paragraphs] have [name] and write it as a name: somewhere with a
/// capital letter that the start of a sentence does not explain. A single word
/// that only ever starts a sentence counts too, unless it is also written small.
/// Scripts without capitals skip this rule.
bool isNameIn(String name, List<String> paragraphs) {
  final query = NameQuery(name);
  if (!query.isLongEnough || query.key == 'none') return false;
  var startsSentence = false;
  var isSmall = false;
  for (final paragraph in paragraphs) {
    for (final (:runes, :start, :end) in query.placesIn(paragraph)) {
      var hasCase = false;
      var isExplained = false;
      for (var i = start; i < end; i++) {
        final (:cased, :capital) = _caseOf(runes[i]);
        hasCase |= cased;
        if (!capital) continue;
        if (i > start || !_isSentenceStart(runes, start)) return true;
        isExplained = true;
      }
      if (!hasCase) return true;
      if (isExplained) {
        startsSentence = true;
      } else {
        isSmall = true;
      }
    }
  }
  return startsSentence && !isSmall && !query.key.contains(' ');
}

({bool cased, bool capital}) _caseOf(int rune) {
  // Georgian has capitals in Unicode that no book uses for names.
  if (rune >= 0x10D0 && rune <= 0x10FF) return (cased: false, capital: false);
  final letter = String.fromCharCode(rune);
  final capital = letter.toLowerCase() != letter;
  return (cased: capital || letter.toUpperCase() != letter, capital: capital);
}

final _sentenceStart = '.!?…。！？:\n$_quotes'.runes.toSet();

/// Whether the word at [at] would have a capital letter whatever it is.
bool _isSentenceStart(List<int> runes, int at) {
  for (var i = at - 1; i >= 0; i--) {
    if (_sentenceStart.contains(runes[i])) return true;
    if (_letterOrDigit.hasMatch(String.fromCharCode(runes[i]))) return false;
  }
  return true;
}
