/// How many tokens a text is, without the tokenizer of the model, and how to
/// cut a text into pieces that fit (add-book-summaries design D7).
///
/// Every model counts differently, so there are two numbers. By
/// [TokenEstimate.most] Golpo decides what fits. By [TokenEstimate.expected]
/// an answer is judged: a server that read less than half of it has not read
/// everything. Half of it must stay below what a good server reports, or a
/// good answer would be thrown away.
///
/// Measured on 2026-12-30 with Gemma 4 26B, in tokens for each character:
/// Bengali 0.22, Hindi 0.26, Russian 0.25, Arabic 0.31, Greek 0.41, Japanese
/// 0.65, Chinese 0.71, Korean 0.53, Hebrew 0.47, Tamil 0.21, Thai 0.37,
/// Georgian 0.43, Burmese 0.35, Khmer 0.46, Amharic 0.56. English novels had 3.7 to 4.3 characters for a token
/// (0.23 to 0.27), nearly the same with Gemma 4, Qwen 3.5 and gpt-oss. `most`
/// lies well above these numbers. Older models can need more for scripts other
/// than Latin, also more than `most`. Scripts that are not in this list were
/// not measured; their numbers are a cautious guess.
///
/// Going through a million tokens takes a phone a good part of a second. What
/// may be that long goes through [estimateLongText], [cutToFit] and [packToFit],
/// which give way to other work every few milliseconds.
library;

import 'dart:math' show min;

import 'pace.dart';

/// The two estimates of one text.
typedef TokenEstimate = ({int most, int expected});

/// Characters between two looks at the clock.
const _stride = 4096;

/// The estimate for [text]. Linear in its length.
TokenEstimate estimateTokens(String text) => _rounded(_weigh(text));

/// The same number as [estimateTokens], without holding up the screen.
Future<TokenEstimate> estimateLongText(String text) async {
  final pace = Pace();
  var (most, expected) = (0, 0);
  for (var start = 0; start < text.length;) {
    var end = min(start + _stride, text.length);
    // Not between the two halves of one character.
    if (end < text.length && text.codeUnitAt(end) & 0xFC00 == 0xDC00) end++;
    final (m, e) = _weigh(text.substring(start, end));
    most += m;
    expected += e;
    start = end;
    await pace.giveWay();
  }
  return _rounded((most, expected));
}

TokenEstimate _rounded((int, int) thousandths) =>
    (most: (thousandths.$1 / 1000).ceil(), expected: thousandths.$2 ~/ 1000);

(int, int) _weigh(String text) {
  var most = 0;
  var expected = 0;
  for (final rune in text.runes) {
    final (m, e) = _weightOf(rune);
    most += m;
    expected += e;
  }
  return (most, expected);
}

/// What [text] uses of a budget, with the empty line that sets it apart.
int tokenCost(String text) => estimateTokens(text).most + _emptyLine;

/// The same number as [tokenCost], without holding up the screen.
Future<int> longTextCost(String text) async =>
    (await estimateLongText(text)).most + _emptyLine;

const _emptyLine = 2;

/// Thousandths of a token for [rune]: (most, expected).
(int, int) _weightOf(int rune) {
  if (rune < 0x80) {
    final letterOrSpace =
        rune == 0x20 ||
        (rune >= 0x41 && rune <= 0x5A) ||
        (rune >= 0x61 && rune <= 0x7A);
    return letterOrSpace ? (400, 380) : (1000, 380);
  }
  // Letters with accents, and the marks that make them.
  if (rune < 0x370) return (1000, 300);
  // Greek, Cyrillic, Armenian, Hebrew, Arabic.
  if (rune < 0x700) return (900, 300);
  // The scripts of India, from Devanagari to Sinhala.
  if (rune >= 0x900 && rune < 0xE00) return (1000, 200);
  // Thai; Burmese and Georgian; Ethiopic; Khmer.
  if ((rune >= 0xE00 && rune < 0xE80) ||
      (rune >= 0x1000 && rune < 0x1100) ||
      (rune >= 0x1200 && rune < 0x13A0) ||
      (rune >= 0x1780 && rune < 0x1800)) {
    return (1200, 200);
  }
  // More letters with accents (Vietnamese), dashes and curly quotes.
  if (rune >= 0x1E00 && rune < 0x2070) return (1500, 300);
  // Chinese, Japanese and Korean.
  if ((rune >= 0x3000 && rune < 0xA000) ||
      (rune >= 0xAC00 && rune < 0xD7B0) ||
      (rune >= 0xF900 && rune < 0xFB00) ||
      (rune >= 0xFF00 && rune < 0xFFF0)) {
    return (1500, 800);
  }
  // Not measured: some models use nearly a token for each byte.
  return rune < 0x10000 ? (2500, 200) : (4000, 200);
}

/// [text] in pieces of at most [budget] by [tokenCost], cut after a sentence
/// where that leaves a piece at least half full, else at a space, else
/// anywhere between two characters. Nothing is left out.
Future<List<String>> cutToFit(String text, int budget) async {
  if (await longTextCost(text) <= budget) return [text];
  final pace = Pace();
  final room = (budget - _emptyLine) * 1000;
  assert(room >= 4000, 'no room for a single character');
  final pieces = <String>[];
  var start = 0;
  var sentence = 0;
  var space = 0;
  var used = 0;
  // What was used up to the last sentence end and the last space.
  var atSentence = 0;
  var atSpace = 0;
  var at = 0;
  var seen = 0;
  for (final rune in text.runes) {
    final weight = _weightOf(rune).$1;
    if (used + weight > room) {
      final (cut, upTo) = atSentence * 2 >= room
          ? (sentence, atSentence)
          : space > start
          ? (space, atSpace)
          : (at, used);
      pieces.add(text.substring(start, cut));
      start = cut;
      used -= upTo;
      atSentence = sentence > start ? atSentence - upTo : 0;
      atSpace = space > start ? atSpace - upTo : 0;
    }
    used += weight;
    at += rune > 0xFFFF ? 2 : 1;
    if (_sentenceEnds.contains(rune)) (sentence, atSentence) = (at, used);
    if (rune == 0x20 || rune == 0x0A) (space, atSpace) = (at, used);
    if (++seen % _stride == 0 && pace.isDue) await pace.rest();
  }
  pieces.add(text.substring(start));
  return pieces;
}

final _sentenceEnds = '.!?…。！？।۔؟'.runes.toSet();

/// [pieces] in groups that cost at most [budget] each, in order and about
/// equally full. A piece that is too large must be cut before.
Future<List<List<T>>> packToFit<T>(
  List<T> pieces,
  int budget,
  String Function(T piece) textOf,
) async {
  final pace = Pace();
  final costs = <int>[];
  for (final piece in pieces) {
    costs.add(await longTextCost(textOf(piece)));
    await pace.giveWay();
  }
  final total = costs.fold(0, (a, b) => a + b);
  final wanted = (total / budget).ceil();
  final groups = <List<T>>[];
  var consumed = 0;
  var used = 0;
  for (final (i, piece) in pieces.indexed) {
    final isFull = used + costs[i] > budget;
    final hasShare =
        groups.length < wanted && consumed * wanted >= total * groups.length;
    if (groups.isEmpty || isFull || hasShare) {
      groups.add([]);
      used = 0;
    }
    groups.last.add(piece);
    used += costs[i];
    consumed += costs[i];
  }
  return groups;
}
