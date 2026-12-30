// Counting tokens cautiously and cutting a text to fit (add-book-summaries D7).
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';

import 'package:golpo_core/src/summaries/token_estimate.dart';
import 'package:test/test.dart';

const _texts = {
  'English': 'The stranger came early in February, one wintry day. ',
  'German': 'Der Fremde kam früh im Februar, an einem Wintertag. ',
  'Russian': 'Незнакомец появился в начале февраля. ',
  'Chinese': '陌生人在二月初的一个冬日来到这里。',
  'Hindi': 'अजनबी फरवरी की शुरुआत में आया। ',
  'Bengali': 'আগন্তুক ফেব্রুয়ারির শুরুতে এসেছিল। ',
  'emoji': '👩‍🚀🚀',
  'no spaces': 'abcdefghijklmnopqrstuvwxyz',
};

void main() {
  for (final MapEntry(key: name, value: unit) in _texts.entries) {
    final text = unit * 400;

    test('$name: the high estimate is above the low one, and not absurd', () {
      final e = estimateTokens(text);
      expect(e.most, greaterThanOrEqualTo(e.expected));
      expect(e.expected, greaterThan(0));
      expect(e.most, lessThanOrEqualTo(utf8.encode(text).length));
    });

    test('$name: pieces fit and nothing is lost', () {
      final pieces = cutToFit(text, 300);
      expect(pieces.join(), text);
      expect(pieces.length, greaterThan(1));
      for (final p in pieces) {
        expect(tokenCost(p), lessThanOrEqualTo(300));
        // No surrogate pair was cut in two.
        expect(utf8.decode(utf8.encode(p)), p);
      }
      // Well filled, so that no request is wasted.
      for (final p in pieces.take(pieces.length - 1)) {
        expect(tokenCost(p), greaterThan(140));
      }
    });
  }

  test('a complete answer is never taken for one that was cut off', () {
    // Tokens for each character, as Gemma 4 26B counted them.
    for (final (letter, measured) in [
      ('த', 0.21),
      ('မ', 0.35),
      ('ก', 0.37),
      ('ა', 0.43),
      ('ក', 0.46),
      ('ש', 0.47),
      ('한', 0.53),
      ('አ', 0.56),
    ]) {
      final (:most, :expected) = estimateTokens(letter * 1000);
      expect(most, greaterThan(measured * 1000 * 1.5), reason: letter);
      expect(expected / 2, lessThan(measured * 1000 * 0.8), reason: letter);
      expect(most, lessThanOrEqualTo(1500), reason: letter);
    }
  });

  test('a cut falls between two sentences where there are any', () {
    for (final p in cutToFit(_texts['English']! * 100, 300)) {
      expect(p.trim(), endsWith('.'));
    }
  });

  test('groups keep the order, fit and are about equally full', () {
    final pieces = [for (var i = 0; i < 40; i++) '$i ${'word ' * (i % 7 + 3)}'];
    final groups = packToFit(pieces, 120, (p) => p);
    expect([for (final g in groups) ...g], pieces);
    final costs = [
      for (final g in groups) g.fold(0, (sum, p) => sum + tokenCost(p)),
    ];
    expect(costs, everyElement(lessThanOrEqualTo(120)));
    expect(costs, everyElement(greaterThan(40)));
    expect(tokenCost(groups.first.join('\n\n')), lessThanOrEqualTo(120));
  });
}
