/// Shared fixtures of the correction point tests and steps (task 3.18).
library;

import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';

/// A chapter of 1000 counted words in ten blocks of 100.
final correctionChapter = ChapterWordIndex(
  id: 'c',
  totalWords: 1000,
  matter: MatterPlacement.body,
  blockStarts: Int32List.fromList([for (var i = 0; i < 10; i++) i * 100]),
);

/// The audio side the matcher reads.
final class CorrectionAudio implements AudioChapterLibrary {
  List<String> titles = [];

  @override
  Future<AudioBookFacts?> read(String bookId) async => AudioBookFacts(
    title: 'Book',
    files: [
      AudioFileFacts(
        index: 0,
        name: 'a.mp3',
        duration: Duration(milliseconds: titles.length * 1000),
      ),
    ],
    chapters: [
      for (var i = 0; i < titles.length; i++)
        PlayableChapter(
          index: i,
          title: titles[i],
          start: Duration(milliseconds: i * 1000),
          end: Duration(milliseconds: (i + 1) * 1000),
        ),
    ],
  );
}

final class CorrectionTexts implements TextChapterTitles {
  List<String> titles = [];

  @override
  Future<List<String>?> titlesOf(String textId) async => titles;
}

/// `Chapter 1` .. `Chapter n`.
List<String> chapterNames(int n) => [for (var i = 1; i <= n; i++) 'Chapter $i'];
