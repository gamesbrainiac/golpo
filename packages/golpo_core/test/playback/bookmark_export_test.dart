import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

Duration s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

Bookmark bm(
  int id,
  Duration at, {
  BookmarkKind kind = BookmarkKind.manual,
  String? note,
}) => Bookmark(
  id: id,
  bookId: 'dune',
  positionMs: at.inMilliseconds,
  createdAt: DateTime.utc(2026, 1, 1),
  kind: kind,
  note: note,
);

/// Two hours in two chapters.
BookTimeline twoChapters() => BookTimeline(
  fileDurations: [s(7200)],
  chapters: const [
    PlayableChapter(
      index: 0,
      title: 'Opening',
      start: Duration.zero,
      end: Duration(seconds: 3600),
    ),
    PlayableChapter(
      index: 1,
      title: 'The Desert Planet',
      start: Duration(seconds: 3600),
      end: Duration(seconds: 7200),
    ),
  ],
  bookTitle: 'Dune',
);

/// The committed fixture, found from the package or from the repo root.
File _fixture() {
  for (final path in [
    'test/fixtures/bookmark_export.txt',
    'packages/golpo_core/test/fixtures/bookmark_export.txt',
  ]) {
    final file = File(path);
    if (file.existsSync()) return file;
  }
  throw StateError('bookmark_export.txt fixture not found');
}

void main() {
  test('the export text matches the committed fixture', () {
    final text = bookmarkExportText(
      bookTitle: 'Dune',
      timeline: twoChapters(),
      bookmarks: [
        bm(1, s(300), note: 'Great quote'),
        bm(2, s(2100), kind: BookmarkKind.automatic),
        bm(3, s(3723), note: 'Back to the sand'),
      ],
    );
    expect(text, _fixture().readAsStringSync());
  });

  test('an empty list gives the title and nothing else', () {
    expect(
      bookmarkExportText(bookTitle: 'Dune', bookmarks: const []),
      'Dune\n\n',
    );
  });

  test(
    'a book without chapters omits the chapter, and so does a note-less line',
    () {
      final text = bookmarkExportText(
        bookTitle: 'Dune',
        bookmarks: [
          bm(1, s(65)),
          bm(2, s(70), note: 'Note'),
        ],
      );
      expect(text, 'Dune\n\n1:05\n1:10 - Note\n');
    },
  );
}
