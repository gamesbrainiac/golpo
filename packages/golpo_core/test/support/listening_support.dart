/// Shared by the tests of the search by listening (LOC-201): the fixture books
/// as chapters and index, windows cut out of them, and a recogniser that makes
/// mistakes at a chosen rate from a fixed seed.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:golpo_core/golpo_core.dart';

import '../bdd/runner.dart' show findRepoRoot;
import 'chapter_matching_fixtures.dart' show realWorldChapterMatchingFixtureDir;
import 'epub_convert_support.dart';

/// Milliseconds per narrated word in the made windows (200 words a minute).
const msPerWord = 300;

/// A text with its index and the words as the index counts them.
final class ListeningBook {
  ListeningBook(this.name, List<TextChapter> chapters)
    : chapters = List.unmodifiable(chapters),
      index = buildWordIndex(
        TextDocument(converterVersion: 1, chapters: chapters),
      ) {
    for (var c = 0; c < chapters.length; c++) {
      final list = <String>[];
      for (var b = 0; b < chapters[c].blocks.length; b++) {
        if (index.chapters[c].wordsInBlock(b) == 0) continue;
        forEachWordRun(chapters[c].blocks[b].plainText, (r, s, e, kind, n) {
          for (var k = 0; k < n; k++) {
            final from = kind == WordRunKind.spaceless ? s + 3 * k : s;
            final to = kind == WordRunKind.spaceless ? min(e, from + 3) : e;
            list.add(String.fromCharCodes(r.sublist(from, to)));
          }
        });
      }
      words.add(list);
    }
  }

  final String name;
  final List<TextChapter> chapters;
  final WordIndex index;

  /// The counted words of each chapter: word `n` of the index is entry `n - 1`.
  final List<List<String>> words = [];

  /// Chapters read by the last [find], in order.
  final List<int> read = [];

  TextChapter? _read(int c) {
    read.add(c);
    return chapters[c];
  }

  /// Searches; [estimate] as the app would have it.
  Future<ListeningResult> find(
    HeardWindow heard, {
    ChapterEstimate? estimate,
    bool Function()? isCancelled,
  }) {
    read.clear();
    return findByListening(
      heard: heard,
      index: index,
      readChapter: _read,
      estimate: estimate,
      isCancelled: isCancelled,
    );
  }

  /// The estimate of an audio chapter matched to text chapter [c] whose
  /// narration takes [msPerWord] a word.
  ChapterEstimate estimateFor(int c) => buildChapterEstimate(
    index: index,
    origin: AudioChapterOrigin.metadata,
    durationMs: max(1, words[c].length * msPerWord),
    textChapter: c,
  );

  /// The estimate of one long file over the whole body.
  ChapterEstimate wholeBookEstimate() => buildChapterEstimate(
    index: index,
    origin: AudioChapterOrigin.wholeBook,
    durationMs: index.bodyWords * msPerWord,
    textChapter: null,
    wholeBook: true,
  );
}

/// The book in EPUB [path], converted by the app's own converter.
Future<ListeningBook> epubListeningBook(String name, String path) async =>
    ListeningBook(
      name,
      convertedChapters(await convertEpubBytes(File(path).readAsBytesSync())),
    );

/// The real test book: LibriVox reads this Project Gutenberg text.
Future<ListeningBook> beaconBook() => epubListeningBook(
  'Beacon Second Reader',
  '${realWorldChapterMatchingFixtureDir().path}/beacon-second-reader/book.epub',
);

/// The real recognitions in `test/fixtures/listening/[file]`, found from the
/// package folder and from the repository root alike.
List<Map<String, Object?>> listeningSamples(String file) {
  final path =
      '${findRepoRoot().path}/packages/golpo_core/test/fixtures/listening/$file';
  final json =
      jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>;
  return (json['samples']! as List).cast();
}

/// A one-paragraph-per-string chapter.
TextChapter chapterOf(String id, List<String> paragraphs, {String? title}) =>
    TextChapter(
      id: id,
      title: title ?? 'Story $id',
      blocks: [
        for (final p in paragraphs) ParagraphBlock([TextRun(p)]),
      ],
    );

/// [words] as a recogniser would return them, each with its time.
HeardWindow windowOf(List<String> words, {int startMs = 0}) => HeardWindow(
  startMs: startMs,
  endMs: startMs + words.length * msPerWord,
  words: [
    for (var i = 0; i < words.length; i++)
      RecognisedWord(
        words[i],
        startMs: i * msPerWord,
        endMs: (i + 1) * msPerWord,
      ),
  ],
);

/// [words] of [book]'s chapter [c] from word [from] (0-based), heard with
/// [errorRate] of them wrong: replaced by another word of the book or by a
/// misspelling, left out, doubled or followed by a stray word, joined with the
/// next, or split. Times stay those of the narration.
HeardWindow hearWithErrors(
  ListeningBook book,
  int c,
  int from,
  int count,
  double errorRate,
  Random random, {
  int shiftMs = 0,
}) {
  final text = book.words[c];
  final out = <RecognisedWord>[];
  void say(String word, int i, [int length = 1]) => out.add(
    RecognisedWord(
      word,
      startMs: i * msPerWord,
      endMs: (i + length) * msPerWord,
      confidence: random.nextBool() ? null : 0.3 + random.nextDouble() * 0.7,
    ),
  );
  String any() {
    while (true) {
      final chapter = book.words[random.nextInt(book.words.length)];
      if (chapter.isNotEmpty) return chapter[random.nextInt(chapter.length)];
    }
  }

  for (var i = 0; i < count; i++) {
    final word = text[from + i];
    if (random.nextDouble() >= errorRate) {
      say(word, i);
      continue;
    }
    switch (random.nextInt(10)) {
      case < 4:
        say(any(), i);
      case < 6:
        final at = random.nextInt(word.length);
        final letter = String.fromCharCode(97 + random.nextInt(26));
        say(word.replaceRange(at, at + 1, letter), i);
      case 6 || 7:
        break;
      case 8:
        say(word, i);
        say(random.nextBool() ? word : any(), i);
      default:
        if (i + 1 < count) {
          say('$word${text[from + i + 1]}', i, 2);
          i++;
        } else {
          say(word, i);
        }
    }
  }
  final start = from * msPerWord + shiftMs;
  return HeardWindow(
    words: out,
    startMs: start,
    endMs: start + count * msPerWord,
  );
}

/// What came out of many windows.
final class ListeningTally {
  int found = 0;
  int unsure = 0;
  int nothing = 0;
  int wrong = 0;

  /// The most words a right hit was off.
  int worst = 0;
  final List<String> wrongs = [];

  int get total => found + unsure + nothing + wrong;

  String share(int n) => '${(100 * n / total).toStringAsFixed(1)}%';

  /// Counts [result]; the truth is that the narration is in chapter [c] and
  /// `audioMs - shiftMs` is [msPerWord] per word. More than four words off
  /// is wrong (about a second).
  void add(ListeningResult result, int c, {int shiftMs = 0, String? note}) {
    switch (result) {
      case ListeningFound():
        final truth = (result.audioMs - shiftMs) / msPerWord;
        final off = (result.wordOffset - truth).abs().ceil();
        if (result.chapter != c || off > 4) {
          wrong++;
          wrongs.add('$note: $result, truth chapter $c word $truth');
        } else {
          found++;
          worst = max(worst, off);
        }
      case ListeningUnsure():
        unsure++;
      case ListeningNothing():
        nothing++;
    }
  }

  @override
  String toString() =>
      'found ${share(found)}, unsure ${share(unsure)}, '
      'nothing ${share(nothing)}, WRONG ${share(wrong)} of $total '
      '(right hits at most $worst words off)';
}
