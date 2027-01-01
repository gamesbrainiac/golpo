// Maps of real recordings against true times (MAP-102): one chapter that is in
// the repository, and seven chapters of the trial where its data is there.
@Timeout(Duration(minutes: 2))
library;

import 'dart:convert';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../../bdd/runner.dart' show findRepoRoot;
import '../../support/map_support.dart';

void main() {
  test('the chapter in the repository is followed to the sentence', () {
    final chapter = RealChapter.fixture(findRepoRoot().path);
    final book = MapBook([('Chapter 5', chapter.paragraphs)]);
    final result = mapOfOneFile(book, chapter.heard, chapter.durationMs);
    final map = (result as MapFits).map;
    printOnFailure('$result ${map.soundGaps} ${map.textGaps}');
    expect(result.foundWords / book.words.length, greaterThan(0.94));
    final error = errorOf(map, book, chapter);
    printOnFailure('$error');
    expect(error.medianS, lessThanOrEqualTo(0.15));
    expect(error.p90S, lessThanOrEqualTo(0.7));
    expect(error.sentence, greaterThan(0.9));
    // The announcement before the chapter and the words after it.
    expect(map.soundGaps, hasLength(lessThanOrEqualTo(2)));
    expect(map.soundGaps.first.fromMs, 0);
    expect(map.textGaps, isEmpty);
  });

  // The data is not in the repository; GOLPO_MAP_TRIAL names its folder.
  final trial = Directory(
    Platform.environment['GOLPO_MAP_TRIAL'] ?? 'no-trial-data',
  );
  final there = File('${trial.path}/mac-out/H06b.tsv').existsSync();
  test('the trial chapters, alone and as one book', () {
    final chapters = [
      for (final (text, heard, truth) in [
        for (var c = 1; c <= 6; c++) ('p0$c', 'H0$c', 'w0$c'),
        ('p06', 'H06b', 'wo06'),
      ])
        _trial(trial.path, text, heard, truth),
    ];
    for (final (c, chapter) in chapters.indexed) {
      final book = MapBook([('Chapter', chapter.paragraphs)]);
      final result = mapOfOneFile(book, chapter.heard, chapter.durationMs);
      final map = (result as MapFits).map;
      final error = errorOf(map, book, chapter);
      final bytes = encodeAudioTextMap(map.files.single!).length;
      printOnFailure(
        '${c + 1}: $error found ${result.foundWords} of '
        '${book.words.length}, $bytes bytes, '
        '${map.soundGaps} ${map.textGaps}',
      );
      expect(error.medianS, lessThanOrEqualTo(0.2));
      expect(error.sentence, greaterThan(0.9));
    }

    // The first six as a book: as six files, and as one file of three hours.
    final six = chapters.sublist(0, 6);
    final book = MapBook([
      for (final (c, chapter) in six.indexed)
        ('Chapter ${c + 1}', chapter.paragraphs),
    ]);
    final files = MapMaker(
      text: book.text,
      fileDurationsMs: [for (final c in six) c.durationMs],
    );
    final starts = <int>[];
    final joined = <HeardWord>[];
    var length = 0;
    for (final (f, chapter) in six.indexed) {
      files.add(wholeFile(chapter.heard, chapter.durationMs, file: f));
      starts.add(length);
      joined.addAll([
        for (final w in chapter.heard)
          HeardWord(w.text, w.startMs + length, w.endMs + length),
      ]);
      length += chapter.durationMs;
    }
    final inFiles = (files.result() as MapFits).map;
    final inOne = (mapOfOneFile(book, joined, length) as MapFits).map;
    for (final (f, chapter) in six.indexed) {
      final error = errorOf(
        inFiles,
        book,
        chapter,
        wordsBefore: book.firstWords[f] - 1,
        file: f,
      );
      printOnFailure('file ${f + 1}: $error');
      expect(error.medianS, lessThanOrEqualTo(0.2));
      expect(error.sentence, greaterThan(0.9));
    }
    for (var word = 1; word <= book.words.length; word++) {
      final a = inFiles.timeOf(word);
      final b = inOne.timeOf(word);
      expect(b.state, a.state, reason: 'word $word');
      expect(b.ms, closeTo(starts[a.file!] + a.ms!, 100), reason: '$word');
    }

    // Every chapter against its own text and the next: only its own fits.
    for (final (c, chapter) in chapters.indexed) {
      for (final t in [c % 6, (c + 1) % 6]) {
        final fits = mapOfOneFile(
          MapBook([('Chapter', six[t].paragraphs)]),
          chapter.heard,
          chapter.durationMs,
        );
        expect(fits is MapFits, t == (c == 6 ? 5 : c), reason: '$c with $t');
      }
    }
  }, skip: there ? false : 'the data of the trial is not on this computer');
}

RealChapter _trial(String root, String text, String heard, String truth) {
  List<Object?> list(String name) =>
      jsonDecode(File('$root/data/$name.json').readAsStringSync())
          as List<Object?>;
  final words = [
    for (final line in File(
      '$root/mac-out/$heard.tsv',
    ).readAsLinesSync().skip(1))
      if (line.split('\t') case [final w, final a, final b])
        HeardWord(
          w,
          (double.parse(a) * 1000).round(),
          (double.parse(b) * 1000).round(),
        ),
  ];
  return RealChapter(
    paragraphs: list(text).cast(),
    durationMs: words.last.endMs + 1000,
    heard: words,
    trueWords: [
      for (final w in list(truth))
        if (w case [final String t, final num a, _]) (t, (a * 1000).round()),
    ],
  );
}
