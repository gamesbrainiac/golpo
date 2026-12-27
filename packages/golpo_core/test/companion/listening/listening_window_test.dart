// Which seconds of which file are heard (LOC-503).
@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

Duration _s(int seconds) => Duration(seconds: seconds);

BookTimeline _book(List<int> files, [List<int> chapters = const []]) =>
    BookTimeline(
      fileDurations: [for (final f in files) _s(f)],
      chapters: [
        for (final (i, s) in chapters.indexed)
          PlayableChapter(index: i, title: '$i', start: _s(s), end: _s(s)),
      ],
    );

void main() {
  test('one file with chapters: the file runs on, the chapter begins anew', () {
    final w = ListeningWindow.before(_book([3000], [0, 1000]), _s(1720))!;
    expect((w.fileIndex, w.fileStart, w.fileEnd), (0, _s(1705), _s(1720)));
    expect(
      (w.audioChapter, w.startMs, w.positionMs, w.chapterMs),
      (1, 705000, 720000, 2000000),
    );
    expect(w.origin, AudioChapterOrigin.metadata);
  });

  test('many files without chapters: each file is a chapter', () {
    final w = ListeningWindow.before(_book([600, 700, 800]), _s(1400))!;
    expect((w.fileIndex, w.fileStart, w.fileEnd), (2, _s(85), _s(100)));
    expect((w.audioChapter, w.startMs, w.positionMs), (2, 85000, 100000));
    expect(w.origin, AudioChapterOrigin.files);
  });

  test('a chapter that begins in the middle of a file and goes over the next '
      'file', () {
    // Chapter 1 is 900 to 2500: from 900 of file 0 to 1500 of file 1.
    final book = _book([1000, 2000], [0, 900, 2500]);
    final inFirst = ListeningWindow.before(book, _s(950))!;
    expect(
      (inFirst.fileIndex, inFirst.fileStart, inFirst.fileEnd),
      (0, _s(935), _s(950)),
    );
    expect((inFirst.startMs, inFirst.positionMs), (35000, 50000));
    final inSecond = ListeningWindow.before(book, _s(1300))!;
    expect(
      (inSecond.fileIndex, inSecond.fileStart, inSecond.fileEnd),
      (1, _s(285), _s(300)),
    );
    expect((inSecond.audioChapter, inSecond.positionMs), (1, 400000));
  });

  test('is cut at the start of the file, inside a chapter', () {
    final w = ListeningWindow.before(_book([1000, 2000], [0, 900]), _s(1010))!;
    expect((w.fileIndex, w.fileStart, w.fileEnd), (1, Duration.zero, _s(10)));
    expect((w.startMs, w.positionMs), (100000, 110000));
  });

  test('is cut at the start of the chapter, inside a file', () {
    final w = ListeningWindow.before(_book([3000], [0, 1000]), _s(1009))!;
    expect((w.fileStart, w.fileEnd), (_s(1000), _s(1009)));
    expect((w.startMs, w.positionMs), (0, 9000));
  });

  test('is empty exactly at the start of a file or chapter', () {
    final book = _book([1000, 2000], [0, 1500]);
    expect(ListeningWindow.before(book, _s(1000))!.duration, Duration.zero);
    expect(ListeningWindow.before(book, _s(1500))!.duration, Duration.zero);
    expect(ListeningWindow.before(book, Duration.zero)!.duration, _s(0));
  });

  test('is the last seconds at the end of the book', () {
    final w = ListeningWindow.before(_book([1000, 2000]), _s(9999))!;
    expect((w.fileIndex, w.fileStart, w.fileEnd), (1, _s(1985), _s(2000)));
  });

  test('follows a corrected file length', () {
    final book = _book(
      [1000, 2000],
      [0, 1000],
    ).withCorrectedDuration(0, _s(1010));
    final w = ListeningWindow.before(book, _s(1110))!;
    expect((w.fileIndex, w.fileStart, w.fileEnd), (1, _s(85), _s(100)));
    expect((w.audioChapter, w.positionMs), (1, 100000));
  });

  test('one file without chapters, and no window without a length', () {
    final w = ListeningWindow.before(_book([3000]), _s(20))!;
    expect(w.origin, AudioChapterOrigin.wholeBook);
    expect(ListeningWindow.before(_book([0]), _s(20)), isNull);
  });
}
