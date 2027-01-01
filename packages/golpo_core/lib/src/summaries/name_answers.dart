/// Reads the names a model found in a chapter, and keeps only those that the
/// text really has (add-book-summaries design D20, "Reading the answer" and
/// "The check"). Nothing here is thrown or logged with a name in it.
library;

import 'dart:convert' show LineSplitter;

import 'name_query.dart';
import 'pace.dart';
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

/// More lines, and more names in one, come only from a model that lost its way.
/// It is asked for 18 lines.
const _mostLines = 200;
const _mostNames = 20;

/// The names in [answer] that stay when they are checked against [paragraphs],
/// the text that was sent, each as the text writes it. Empty when there are
/// none, null when the answer cannot be read. Gives way to other work, because
/// the text can be a million tokens long.
Future<List<FoundName>?> readNames(
  String answer,
  List<String> paragraphs,
) async {
  final book = await NameChecker.of(paragraphs);
  final found = <FoundName>[];
  // Where the entry with a first name is.
  final places = <(SummaryKind, String), int>{};
  var isReadable = false;
  for (final line in linesOf(answer).take(_mostLines)) {
    if (_hyphen.hasMatch(line)) isReadable = true;
    final match = _entry.firstMatch(line);
    if (match == null) continue;
    isReadable = true;
    final kind = match[1]!.toUpperCase() == 'PLACE'
        ? SummaryKind.place
        : SummaryKind.character;
    final parts = match[2]!.split('|');
    final names = <String, String>{};
    for (final part in parts.first.split(';').take(_mostNames)) {
      final name = await book.nameOf(_trim(part, _aroundName));
      if (name != null) names.putIfAbsent(NameQuery(name).key, () => name);
    }
    if (names.isEmpty) continue;
    final said = parts.length > 1 ? trimLine(parts[1]) : null;
    final place = (kind, names.keys.first);
    final at = places[place];
    if (at == null) {
      places[place] = found.length;
      found.add((kind: kind, names: [...names.values], line: said));
      continue;
    }
    // The model repeats itself. Two people of one name could not be told apart
    // in the list either.
    final before = found[at];
    found[at] = (
      kind: kind,
      names: {
        for (final n in before.names) NameQuery(n).key: n,
        for (final MapEntry(:key, :value) in names.entries)
          if (!before.names.any((n) => NameQuery(n).key == key)) key: value,
      }.values.toList(),
      line: before.line ?? said,
    );
  }
  return isReadable ? found : null;
}

/// The lines of an answer.
Iterable<String> linesOf(String answer) =>
    const LineSplitter().convert(answer).where((l) => l.trim().isNotEmpty);

const _quotes = '"“”„«»‹›‘’\'「」『』';

final Set<int> _aroundLine = ' \t\u00A0\u3000*`'.codeUnits.toSet();
final Set<int> _aroundName = {..._aroundLine, ...'_$_quotes'.codeUnits};

/// [text] without [around] on both sides. No pattern: one that looks for the
/// end of a long run of spaces tries every place of it.
String _trim(String text, Set<int> around) {
  var start = 0;
  var end = text.length;
  while (start < end && around.contains(text.codeUnitAt(start))) {
    start++;
  }
  while (end > start && around.contains(text.codeUnitAt(end - 1))) {
    end--;
  }
  return text.substring(start, end);
}

/// Format and direction characters. The two joiners stay: Persian and the
/// scripts of India are not written right without them.
final _format = RegExp(r'(?![\u200C\u200D])\p{Cf}', unicode: true);

/// Control characters and everything else that would break the line.
final _space = RegExp(r'[\p{Cc}\p{Z}]+', unicode: true);

/// A line is asked for with at most 15 words.
const _longestLine = 200;

/// What a model says about an entry: one line of plain text, without
/// decoration and not too long; null when it says nothing.
String? trimLine(String text) {
  var line = _trim(
    text.replaceAll(_format, '').replaceAll(_space, ' '),
    _aroundLine,
  );
  if (line.length > 1 &&
      _quotes.contains(line[0]) &&
      _quotes.contains(line[line.length - 1]) &&
      !line.substring(1, line.length - 1).contains(_quote)) {
    line = _trim(line.substring(1, line.length - 1), _aroundLine);
  }
  if (!line.contains(_letter)) return null;
  if (line.length <= _longestLine) return line;
  var cut = line.lastIndexOf(' ', _longestLine - 1);
  // One long word, or a script without spaces.
  if (cut < _longestLine ~/ 2) {
    cut = _longestLine - 1;
    if (line.codeUnitAt(cut) & 0xFC00 == 0xDC00) cut--;
  }
  return '${line.substring(0, cut)}…';
}

final _quote = RegExp('[$_quotes]');

/// Says which names a text has.
final class NameChecker {
  NameChecker._(this._paragraphs);

  /// For the text [paragraphs].
  static Future<NameChecker> of(List<String> paragraphs) async {
    final pace = Pace();
    final folded = <FoldedText>[];
    for (final p in paragraphs) {
      folded.add(FoldedText(p));
      await pace.giveWay();
    }
    return NameChecker._(folded);
  }

  final List<FoldedText> _paragraphs;
  final _pace = Pace();
  final _known = <String, String?>{};

  /// [name] as the text writes it, or null when the text does not have it or
  /// does not write it as a name: somewhere with a capital letter that the
  /// start of a sentence does not explain. A single word that only ever starts
  /// a sentence counts too, unless it is also written small. Scripts without
  /// capitals skip this rule.
  Future<String?> nameOf(String name) async {
    final query = NameQuery(name);
    if (_known.containsKey(query.key)) return _known[query.key];
    return _known[query.key] = await _find(query);
  }

  Future<String?> _find(NameQuery query) async {
    if (!query.isLongEnough || query.key == 'none') return null;
    // Better than the first one: not at the start of a sentence, where "the
    // Colonel" has one capital too many, and not in a heading in capitals.
    String? written;
    var best = 0;
    String? atStart;
    var isSmall = false;
    for (final paragraph in _paragraphs) {
      if (_pace.isDue) await _pace.rest();
      for (final place in query.placesIn(paragraph)) {
        final (:runes, :start, :end) = place;
        var hasCase = false;
        var hasSmall = false;
        var isName = false;
        final isStart = _isSentenceStart(runes, start);
        for (var i = start; i < end; i++) {
          final (:cased, :capital) = _caseOf(runes[i]);
          hasCase |= cased;
          hasSmall |= cased && !capital;
          isName |= capital && (i > start || !isStart);
        }
        if (!hasCase) return _textAt(place);
        if (isName) {
          final rank = !hasSmall
              ? 1
              : isStart
              ? 2
              : 3;
          if (rank > best) (best, written) = (rank, _textAt(place));
          if (rank == 3) return written;
        } else if (_caseOf(runes[start]).capital) {
          atStart ??= _textAt(place);
        } else {
          isSmall = true;
        }
      }
    }
    return written ?? (isSmall || query.key.contains(' ') ? null : atStart);
  }

  static String _textAt(NamePlace place) =>
      String.fromCharCodes(place.runes.sublist(place.start, place.end))
          .replaceAll(_format, '')
          .replaceAll(_space, ' ');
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
