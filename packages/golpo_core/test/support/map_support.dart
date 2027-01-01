/// Shared by the tests of the maps between audio and text (MAP-102): made-up
/// books, narrators that make mistakes from a fixed seed, and the error of a
/// map against true times.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';

/// Milliseconds a made narrator takes for a word, of which [wordMs] sound.
const stepMs = 400;
const wordMs = 300;

/// A book as chapters of paragraphs, and everything a map needs of it.
final class MapBook {
  MapBook(List<(String, List<String>)> chapters)
    : document = TextDocument(
        converterVersion: 1,
        chapters: [
          for (final (c, (title, paragraphs)) in chapters.indexed)
            TextChapter(
              id: 'c$c',
              title: title,
              blocks: [
                for (final p in paragraphs) ParagraphBlock([TextRun(p)]),
              ],
            ),
        ],
      ) {
    index = buildWordIndex(document);
    text = MapText.of(document, index);
    space = mapWordSpace(index);
    for (final chapter in document.chapters) {
      firstWords.add(words.length + 1);
      for (final block in chapter.blocks) {
        words.addAll(wordsOf(block.plainText));
      }
    }
  }

  final TextDocument document;
  late final WordIndex index;
  late final MapText text;
  late final BodyWordSpace space;

  /// Word `n` of the map is entry `n - 1`.
  final List<String> words = [];

  /// The first word of each chapter.
  final List<int> firstWords = [];

  /// The sentence that holds [word].
  WordRange sentenceAt(int word) {
    final flat = space.blockOfWord(word)!;
    final at = space.locate(flat)!;
    return sentenceWordsAt(
      document.chapters[at.chapter].blocks[at.block],
      space.startOfBlock(flat),
      word,
    )!;
  }
}

/// The words of [text] as the word index counts them.
List<String> wordsOf(String text) {
  final words = <String>[];
  forEachWordRun(
    text,
    (runes, start, end, _, _) =>
        words.add(String.fromCharCodes(runes.sublist(start, end))),
  );
  return words;
}

/// Made-up sentences: [count] words out of a few thousand, the common ones
/// often, as in a real language. The same [seed] gives the same words.
List<String> madeWords(int count, int seed, {int vocabulary = 6000}) {
  final random = Random(seed);
  const parts = [
    'ba', 'co', 'di', 'fu', 'ga', 'he', 'ki', 'lo', 'mu', 'ne', //
    'pa', 'ro', 'si', 'ta', 'vu', 'we', 'ya', 'zo', 'ran', 'mel',
  ];
  String name(int n) {
    final b = StringBuffer();
    for (var v = n + 1; v > 0; v ~/= parts.length) {
      b.write(parts[v % parts.length]);
    }
    return b.toString();
  }

  return [
    for (var i = 0; i < count; i++)
      name(pow(vocabulary, random.nextDouble()).floor() - 1),
  ];
}

/// [words] as paragraphs of sentences of ten words.
List<String> paragraphs(List<String> words, {int each = 50}) => [
  for (var p = 0; p < words.length; p += each)
    [
      for (var s = p; s < min(p + each, words.length); s += 10)
        '${words.sublist(s, min(s + 10, min(p + each, words.length))).join(' ')}.',
    ].join(' '),
];

/// [words] spoken one after another from [fromMs] on.
List<HeardWord> spoken(List<String> words, {int fromMs = 0}) => [
  for (final (i, w) in words.indexed)
    HeardWord(w, fromMs + i * stepMs, fromMs + i * stepMs + wordMs),
];

String _slip(Random random) => 'qu${'aeiou'[random.nextInt(5)]}x';

/// What a recogniser makes of [words]: one in [oneIn] is wrong, missing or
/// doubled.
List<HeardWord> withSlips(List<HeardWord> words, int oneIn, int seed) {
  final random = Random(seed);
  return [
    for (final w in words)
      if (random.nextInt(oneIn) != 0)
        w
      else
        ...switch (random.nextInt(3)) {
          0 => const <HeardWord>[],
          1 => [HeardWord(_slip(random), w.startMs, w.endMs)],
          _ => [w, HeardWord(w.text, w.endMs, w.endMs + 20)],
        },
  ];
}

/// One whole file with [words].
HeardPiece wholeFile(List<HeardWord> words, int durationMs, {int file = 0}) =>
    HeardPiece(file: file, fromMs: 0, toMs: durationMs, words: words);

/// The map of a book in one file where exactly [words] are heard.
MapResult mapOfOneFile(MapBook book, List<HeardWord> words, int durationMs) {
  final maker = MapMaker(text: book.text, fileDurationsMs: [durationMs])
    ..add(wholeFile(words, durationMs));
  return maker.result();
}

/// A chapter with its recording: the words a recogniser heard and the true
/// times of another one.
final class RealChapter {
  RealChapter({
    required this.paragraphs,
    required this.durationMs,
    required this.heard,
    required this.trueWords,
  });

  /// The chapter in the repository.
  factory RealChapter.fixture(String root) {
    final json = jsonDecode(
      utf8.decode(
        gzip.decode(
          File(
            '$root/packages/golpo_core/test/fixtures/companion_map/'
            'dracula-05.json.gz',
          ).readAsBytesSync(),
        ),
      ),
    ) as Map<String, Object?>;
    return RealChapter(
      paragraphs: (json['text']! as List<Object?>).cast(),
      durationMs: json['durationMs']! as int,
      heard: [
        for (final w in json['heard']! as List<Object?>)
          if (w case [final String t, final int a, final int b])
            HeardWord(t, a, b),
      ],
      trueWords: [
        for (final w in json['true']! as List<Object?>)
          if (w case [final String t, final int a]) (t, a),
      ],
    );
  }

  final List<String> paragraphs;
  final int durationMs;
  final List<HeardWord> heard;
  final List<(String, int)> trueWords;
}

/// How far a map is from the true times.
typedef MapError = ({
  double medianS,
  double p90S,
  double worstS,
  double sentence,
  double wordMedianS,
});

/// The error of [map] in [book], where the chapter of [chapter] starts after
/// [wordsBefore] words of the map and is audio file [file]. Every two seconds
/// the place is looked up; the true times are laid beside the text by a
/// comparison of their own, and only runs of three words count.
MapError errorOf(
  BookAudioMap map,
  MapBook book,
  RealChapter chapter, {
  int wordsBefore = 0,
  int file = 0,
}) {
  final text = [for (final p in chapter.paragraphs) ...wordsOf(p)];
  final heard = <(String, int)>[
    for (final (token, ms) in chapter.trueWords)
      for (final w in wordsOf(token)) (w, ms),
  ];
  String fold(String w) => w.toLowerCase().replaceAll(RegExp("[’'.,]"), '');
  final pairs = _commonRuns(
    [for (final w in text) fold(w)],
    [for (final (w, _) in heard) fold(w)],
  );
  final trueMs = List<int>.filled(text.length, 0);
  for (var p = 0; p < pairs.length; p++) {
    final (i, j) = pairs[p];
    final (i2, j2) = p + 1 < pairs.length ? pairs[p + 1] : pairs[p];
    for (var w = i; w <= i2; w++) {
      trueMs[w] = i2 == i
          ? heard[j].$2
          : heard[j].$2 + (heard[j2].$2 - heard[j].$2) * (w - i) ~/ (i2 - i);
    }
  }
  final errors = <double>[];
  var same = 0;
  var p = 0;
  final end = heard[pairs.last.$2].$2 - 5000;
  for (var q = heard[pairs.first.$2].$2 + 5000; q < end; q += 2000) {
    while (heard[pairs[p + 1].$2].$2 <= q) {
      p++;
    }
    var truth = pairs[p].$1;
    while (truth < pairs[p + 1].$1 - 1 && trueMs[truth + 1] <= q) {
      truth++;
    }
    final got = (map.placeAt(file, q).word - wordsBefore - 1).clamp(
      pairs.first.$1,
      pairs.last.$1,
    );
    errors.add((trueMs[got] - trueMs[truth]).abs() / 1000);
    if (book.sentenceAt(got + 1 + wordsBefore) ==
        book.sentenceAt(truth + 1 + wordsBefore)) {
      same++;
    }
  }
  final words = [
    for (final (i, j) in pairs)
      if (map.timeOf(i + 1 + wordsBefore)
          case MapTime(:final int ms, file: final f) when f == file)
        (ms - heard[j].$2).abs() / 1000,
  ]..sort();
  final sorted = [...errors]..sort();
  return (
    medianS: sorted[sorted.length ~/ 2],
    p90S: sorted[sorted.length * 9 ~/ 10],
    worstS: sorted.last,
    sentence: same / errors.length,
    wordMedianS: words[words.length ~/ 2],
  );
}

/// The longest common sequence, of which only runs of three words are kept.
List<(int, int)> _commonRuns(List<String> a, List<String> b) {
  final n = a.length;
  final m = b.length;
  final ids = <String, int>{};
  final x = [for (final w in a) ids.putIfAbsent(w, () => ids.length)];
  final y = [for (final w in b) ids.putIfAbsent(w, () => ids.length)];
  final best = Uint16List((n + 1) * (m + 1));
  for (var i = n - 1; i >= 0; i--) {
    for (var j = m - 1; j >= 0; j--) {
      final at = i * (m + 1) + j;
      best[at] = x[i] == y[j]
          ? best[at + m + 2] + 1
          : max(best[at + 1], best[at + m + 1]);
    }
  }
  final out = <(int, int)>[];
  final run = <(int, int)>[];
  void keep() {
    if (run.length >= 3) out.addAll(run);
    run.clear();
  }

  var i = 0;
  var j = 0;
  while (i < n && j < m) {
    if (x[i] == y[j]) {
      run.add((i++, j++));
    } else {
      keep();
      if (best[i * (m + 1) + j + 1] >= best[(i + 1) * (m + 1) + j]) {
        j++;
      } else {
        i++;
      }
    }
  }
  keep();
  return out;
}
