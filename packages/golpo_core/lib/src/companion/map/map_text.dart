/// The words of a text, ready to be compared with what was heard.
library;

import 'dart:typed_data';

import '../listening/folded_words.dart';
import '../matching/matter.dart';
import '../model/text_model.dart';
import '../position/word_index.dart';

/// Why a [MapText] cannot be built.
final class MapTextException implements Exception {
  /// Chapter [chapter] is missing or not the one that was counted.
  const MapTextException(this.chapter);

  /// Number of the chapter in the text.
  final int chapter;

  @override
  String toString() => 'MapTextException(chapter $chapter)';
}

/// The most words of a text, or heard in a book, that are compared (the
/// longest novels have about two million).
const int kMaxMapWords = 3000000;

/// Written in one way in books and in another by recognisers, or read out in
/// full. English only: other words need no entry to be found, they only leave
/// a word between two that were found.
const List<List<String>> _sameWords = [
  ['mr', 'mister'],
  ['mrs', 'missus', 'missis'],
  ['dr', 'doctor'],
  ['st', 'saint'],
  ['prof', 'professor'],
  ['capt', 'captain'],
  ['col', 'colonel'],
  ['gen', 'general'],
  ['lt', 'lieutenant'],
  ['rev', 'reverend'],
  ['vol', 'volume'],
  ['etc', 'etcetera'],
  ['ok', 'okay'],
  ['0', 'zero'],
  ['1', 'one'],
  ['2', 'two'],
  ['3', 'three'],
  ['4', 'four'],
  ['5', 'five'],
  ['6', 'six'],
  ['7', 'seven'],
  ['8', 'eight'],
  ['9', 'nine'],
  ['10', 'ten'],
  ['11', 'eleven'],
  ['12', 'twelve'],
  ['13', 'thirteen'],
  ['14', 'fourteen'],
  ['15', 'fifteen'],
  ['16', 'sixteen'],
  ['17', 'seventeen'],
  ['18', 'eighteen'],
  ['19', 'nineteen'],
  ['20', 'twenty'],
  ['30', 'thirty'],
  ['40', 'forty'],
  ['50', 'fifty'],
  ['60', 'sixty'],
  ['70', 'seventy'],
  ['80', 'eighty'],
  ['90', 'ninety'],
  ['1st', 'first'],
  ['2nd', 'second'],
  ['3rd', 'third'],
  ['4th', 'fourth'],
  ['5th', 'fifth'],
  ['6th', 'sixth'],
  ['7th', 'seventh'],
  ['8th', 'eighth'],
  ['9th', 'ninth'],
  ['10th', 'tenth'],
];

/// Gives equal words the same number.
final class WordIds {
  /// Numbers that start with the words in [_sameWords].
  WordIds() {
    final words = FoldedWords();
    for (final group in _sameWords) {
      int? id;
      for (final word in group) {
        words.add(word);
        id = _enter(words, words.length - 1, id);
      }
    }
  }

  // Entries with the same hash are chained.
  final Map<int, int> _byHash = {};
  final List<FoldedWords> _source = [];
  final List<int> _token = [];
  final List<int> _id = [];
  final List<int> _next = [];

  /// The number of token [i] of [words]. Keeps [words].
  int idOf(FoldedWords words, int i) {
    for (var e = _byHash[words.hashOf(i)] ?? -1; e >= 0; e = _next[e]) {
      if (_source[e].same(_token[e], words, i)) return _id[e];
    }
    return _enter(words, i, null);
  }

  int _enter(FoldedWords words, int i, int? id) {
    final hash = words.hashOf(i);
    final entry = _id.length;
    _source.add(words);
    _token.add(i);
    _id.add(id ?? entry);
    _next.add(_byHash[hash] ?? -1);
    _byHash[hash] = entry;
    return _id.last;
  }
}

/// The words of a whole text, numbered as `mapWordSpace` numbers them.
final class MapText {
  MapText._(this.tokens, this.ids, this.idList, this._matter, this.bodyWords);

  /// The folded words.
  final FoldedWords tokens;

  /// Numbers of equal words, shared with the words heard.
  final WordIds ids;

  /// The number of each token.
  final Int32List idList;

  // Ranges of words of front and back matter, `[first, last, ...]`.
  final List<int> _matter;

  /// Words that are not front or back matter: what a narrator is expected to
  /// read.
  final int bodyWords;

  /// All words.
  int get words => tokens.words;

  /// How many of the [rising] words belong to the body.
  int bodyWordsAmong(Iterable<int> rising) {
    var n = 0;
    var m = 0;
    for (final word in rising) {
      while (m < _matter.length && _matter[m + 1] < word) {
        m += 2;
      }
      if (m == _matter.length || word < _matter[m]) n++;
    }
    return n;
  }

  /// The text of a [document] in memory with its [index].
  factory MapText.of(TextDocument document, WordIndex index) {
    final builder = MapTextBuilder(index);
    document.chapters.forEach(builder.addChapter);
    return builder.finish();
  }
}

/// Builds a [MapText] one chapter at a time, so that the parsed book is never
/// in memory as a whole.
final class MapTextBuilder {
  /// A builder for the text that [index] counts.
  MapTextBuilder(this.index);

  /// The word index of the text.
  final WordIndex index;

  final FoldedWords _tokens = FoldedWords();
  final List<int> _matter = [];
  var _chapter = 0;
  var _body = 0;

  /// Adds the next chapter, in the order of the index. Throws a
  /// [MapTextException] when it is not the one that was counted.
  void addChapter(TextChapter chapter) {
    final c = _chapter++;
    if (c >= index.chapters.length) throw MapTextException(c);
    final counted = index.chapters[c];
    if (chapter.blocks.length != counted.blockCount) throw MapTextException(c);
    final before = _tokens.words;
    for (var b = 0; b < chapter.blocks.length; b++) {
      // Nothing is counted where the index leaves a block out.
      if (counted.wordsInBlock(b) == 0) continue;
      _tokens.add(chapter.blocks[b].plainText);
      if (_tokens.words !=
          before + counted.startOfBlock(b) + counted.wordsInBlock(b)) {
        throw MapTextException(c);
      }
    }
    if (counted.totalWords == 0) return;
    if (counted.matter == MatterPlacement.body) {
      _body += counted.totalWords;
    } else {
      _matter.addAll([before + 1, _tokens.words]);
    }
  }

  /// The text. Throws a [MapTextException] when chapters are missing.
  MapText finish() {
    if (_chapter != index.chapters.length) throw MapTextException(_chapter);
    final ids = WordIds();
    final list = Int32List(_tokens.length);
    for (var i = 0; i < list.length; i++) {
      list[i] = ids.idOf(_tokens, i);
    }
    return MapText._(_tokens, ids, list, _matter, _body);
  }
}
