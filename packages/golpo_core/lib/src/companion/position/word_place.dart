/// Which part of a block to point at for one of its words (locate-by-listening
/// task 6.10): the sentence or the paragraph that holds it.
///
/// A sentence is found by its punctuation alone, in any language, with a few
/// rules against the usual mistakes (abbreviations, initials, a quotation that
/// goes on in lower case). Where that is wrong a neighbouring sentence is
/// pointed at too, or a part of this one; the word itself is always in it.
///
/// Pure Dart. Words are counted by [forEachWordRun], as the word index does;
/// ranges are UTF-16 offsets into the block's `plainText`.
library;

import '../model/text_model.dart';
import 'word_index.dart';

/// Offsets into a text, [end] exclusive.
typedef TextPart = ({int start, int end});

/// The most characters of one sentence that are pointed at: about eight lines
/// on a phone. Of a longer one it is the part around the word.
const int kMaxSentenceChars = 300;

/// How many of them may be before the end of the word.
const int _maxBefore = 200;

/// The paragraphs [block] is made of, in reading order, each with its offset
/// in the block's `plainText`: the block itself, or the paragraphs of a quote
/// or list and the cells of a table. None for an image or a rule.
Iterable<({int start, String text})> paragraphsOf(TextBlock block) sync* {
  switch (block) {
    case ParagraphBlock() || HeadingBlock() || PreformattedBlock():
      yield (start: 0, text: block.plainText);
    case BlockQuoteBlock(:final blocks):
      yield* _joined(blocks);
    case ListBlock(:final items):
      var at = 0;
      for (final item in items) {
        for (final p in _joined(item.blocks)) {
          yield (start: at + p.start, text: p.text);
        }
        at += item.plainText.length + 1;
      }
    case TableBlock(:final rows):
      var at = 0;
      for (final row in rows) {
        for (final cell in row) {
          final text = [for (final s in cell.spans) s.plainText].join();
          yield (start: at, text: text);
          at += text.length + 1;
        }
        // An empty row has no cell whose separator was counted.
        if (row.isEmpty) at++;
      }
    case TextImageBlock() || HorizontalRuleBlock():
      break;
  }
}

Iterable<({int start, String text})> _joined(List<TextBlock> blocks) sync* {
  var at = 0;
  for (final block in blocks) {
    for (final p in paragraphsOf(block)) {
      yield (start: at + p.start, text: p.text);
    }
    at += block.plainText.length + 1;
  }
}

/// Where counted word [word] (1-based) of a block is.
typedef WordPlace = ({
  /// The word itself; of a run without spaces (Thai) the whole run.
  TextPart word,

  /// The sentence that holds it, at most [kMaxSentenceChars] long.
  TextPart sentence,

  /// The paragraph that holds it.
  TextPart paragraph,
});

/// The place of counted word [word] (1-based) of [block], or null when it has
/// no such word.
WordPlace? placeOfWord(TextBlock block, int word) {
  if (word < 1) return null;
  var left = word;
  for (final p in paragraphsOf(block)) {
    final runs = _runsOf(p.text);
    for (final run in runs) {
      left -= run.words;
      if (left > 0) continue;
      TextPart at(TextPart r) =>
          (start: p.start + r.start, end: p.start + r.end);
      final here = (start: run.start, end: run.end);
      return (
        word: at(here),
        sentence: at(_sentenceAround(p.text, here, runs)),
        paragraph: at((start: 0, end: p.text.length)),
      );
    }
  }
  return null;
}

typedef _Run = ({int start, int end, int words});

List<_Run> _runsOf(String text) {
  final runs = <_Run>[];
  var rune = 0;
  var unit = 0;
  forEachWordRun(text, (runes, start, end, _, words) {
    // Offsets in code points; those before the run are walked once.
    int unitAt(int target) {
      while (rune < target) {
        unit += runes[rune++] > 0xffff ? 2 : 1;
      }
      return unit;
    }

    final from = unitAt(start);
    runs.add((start: from, end: unitAt(end), words: words));
  });
  return runs;
}

// ---------------------------------------------------------------- sentences

/// The end of a sentence: its marks, the quotes and brackets that close with
/// it, and the space after it (none is needed in Chinese and Japanese).
final RegExp _end = RegExp(
  '(?:([.!?…؟۔।]+)["\'”’“»›)\\]]*(?:\\s»(?=\\s|\$))?\\s+)'
  '|(?:[。！？｡]+[」』”’）]*\\s*)',
);

/// What may stand before the first letter of a sentence.
final RegExp _opening = RegExp('["\'“‘„‚«‹»(\\[¿¡—–*_\\s-]');

/// Words that end in a full stop inside a sentence.
const Set<String> _abbreviations = {
  // English, also the titles other languages share.
  'mr', 'mrs', 'ms', 'messrs', 'dr', 'st', 'prof', 'rev', 'hon', 'gen', 'col',
  'maj', 'capt', 'cpt', 'lt', 'sgt', 'gov', 'sen', 'rep', 'jr', 'sr', 'esq',
  'mt', 'ft', 'vs', 'viz', 'cf', 'ca', 'approx', 'dept',
  // French, German, Dutch, Spanish.
  'mm', 'mme', 'mlle', 'hr', 'frl', 'bzw', 'evtl', 'ggf', 'dhr', 'mevr', 'mw',
  'blz', 'sra', 'srta', 'ud', 'uds',
};

/// Words that do so before a number only ("No. 7", but "No. He left.").
const Set<String> _beforeNumber = {
  'no', 'nos', 'nr', 'vol', 'ch', 'chap', 'p', 'pp', 'fig', 'art', 'sec', //
};

TextPart _sentenceAround(String text, TextPart word, List<_Run> runs) {
  var start = 0;
  var end = text.length;
  for (final m in _end.allMatches(text)) {
    if (!_ends(text, m)) continue;
    if (m.end <= word.start) {
      start = m.end;
    } else {
      end = m.end;
      break;
    }
  }
  while (start < word.start && text[start].trim().isEmpty) {
    start++;
  }
  while (end > word.end && text[end - 1].trim().isEmpty) {
    end--;
  }
  if (end - start <= kMaxSentenceChars) return (start: start, end: end);
  return _partAround(text, word, runs, start, end);
}

/// Whether a sentence really ends at [m].
bool _ends(String text, RegExpMatch m) {
  final marks = m[1];
  if (marks == null) return true;
  var i = m.end;
  while (i < text.length && _opening.hasMatch(text[i])) {
    i++;
  }
  if (i >= text.length) return true;
  final next = text[i];
  // It goes on: "Where?" he asked; a full stop of ". . ."; well ... yes.
  if (next == '.' || next == '…') return false;
  if (next == next.toLowerCase() && next != next.toUpperCase()) return false;
  if (marks != '.') return true;
  var from = m.start;
  while (from > 0 && !_opening.hasMatch(text[from - 1])) {
    from--;
  }
  final before = text.substring(from, m.start);
  // An initial ("J. K. Rowling"), but not the word I.
  if (before.length == 1 && before != 'I' && before != before.toLowerCase()) {
    return false;
  }
  // "U.S. Navy", "e.g. London", "z.B. Berlin".
  if (before.contains('.') && before.split('.').every((s) => s.length == 1)) {
    return false;
  }
  final folded = before.toLowerCase();
  if (_abbreviations.contains(folded)) return false;
  return !(_beforeNumber.contains(folded) && int.tryParse(next) != null);
}

/// The end of a part of a sentence.
final RegExp _pause = RegExp('[,;:]["\'”’»)]*\\s+|[—–]\\s*|[，、；：]');

/// The part around [word] of a sentence that is too long to point at: from
/// one pause to another where there are some, else from word to word.
TextPart _partAround(
  String text,
  TextPart word,
  List<_Run> runs,
  int start,
  int end,
) {
  var from = start;
  final least = word.end - _maxBefore;
  if (least > start) {
    final pauses = _pause
        .allMatches(text, least)
        .map((m) => m.end)
        .takeWhile((at) => at <= word.start - _maxBefore ~/ 2);
    from = pauses.isNotEmpty
        ? pauses.first
        : runs
              .firstWhere(
                (r) => r.start >= least && r.start <= word.start,
                orElse: () => (start: word.start, end: word.end, words: 1),
              )
              .start;
  }
  final most = from + kMaxSentenceChars;
  if (end <= most) return (start: from, end: end);
  var to = word.end;
  for (final r in runs) {
    if (r.end > most) break;
    if (r.end > to) to = r.end;
  }
  int? pause;
  for (final m in _pause.allMatches(text, word.end)) {
    if (m.start + 1 > most) break;
    pause = m.start + 1;
  }
  return (start: from, end: pause ?? to);
}
