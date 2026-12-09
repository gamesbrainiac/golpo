import 'dart:math';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

Duration s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

PlayableChapter ch(int i, String t, num start, num end) =>
    PlayableChapter(index: i, title: t, start: s(start), end: s(end));

/// Files of 60 s, 120 s and 30 s: starts 0, 60, 180; total 210.
BookTimeline threeFiles({List<PlayableChapter> chapters = const []}) =>
    BookTimeline(
      fileDurations: [s(60), s(120), s(30)],
      chapters: chapters,
      fileTitles: ['one', 'two', 'three'],
      bookTitle: 'Book',
    );

void main() {
  group('file mapping', () {
    final t = threeFiles();
    final table = <(num, int, num)>[
      (0, 0, 0),
      (30, 0, 30),
      (59.999, 0, 59.999),
      (60, 1, 0), // boundary maps to start of the next file
      (70, 1, 10),
      (179.999, 1, 119.999),
      (180, 2, 0),
      (209.5, 2, 29.5),
      (210, 2, 30), // very end maps to end of last file
      (500, 2, 30), // clamped above
      (-5, 0, 0), // clamped below
    ];
    for (final (pos, file, off) in table) {
      test('position $pos -> file $file offset $off', () {
        expect(t.toFilePosition(s(pos)), FilePosition(file, s(off)));
      });
    }

    test('file offset -> position, with clamping', () {
      expect(t.fromFilePosition(0, s(0)), s(0));
      expect(t.fromFilePosition(1, s(10)), s(70));
      expect(t.fromFilePosition(0, s(60)), s(60)); // end of file == next start
      expect(t.fromFilePosition(0, s(999)), s(60)); // offset beyond file
      expect(t.fromFilePosition(1, s(-3)), s(60));
      expect(t.fromFilePosition(9, s(5)), s(185)); // index clamped
      expect(t.fromFilePosition(-1, s(5)), s(5));
    });

    test('total, counts and starts', () {
      expect(t.total, s(210));
      expect(t.fileCount, 3);
      expect(t.fileStart(2), s(180));
      expect(t.fileDuration(1), s(120));
      expect(t.fileDuration(7), Duration.zero);
      expect(t.clampPosition(s(1000)), s(210));
    });

    test('empty files are skipped on the way in', () {
      final e = BookTimeline(fileDurations: [s(10), Duration.zero, s(10)]);
      expect(e.toFilePosition(s(10)), FilePosition(2, s(0)));
      expect(e.toFilePosition(s(20)), FilePosition(2, s(10)));
    });

    test('no files or all empty files do not throw', () {
      final none = BookTimeline(fileDurations: const []);
      expect(none.total, Duration.zero);
      expect(none.toFilePosition(s(5)), const FilePosition(0, Duration.zero));
      expect(none.fromFilePosition(3, s(5)), Duration.zero);
      expect(none.chapters, isEmpty);
      expect(none.chapterAt(s(1)), isNull);
      final zero = BookTimeline(fileDurations: [Duration.zero]);
      expect(zero.toFilePosition(s(1)), const FilePosition(0, Duration.zero));
      expect(zero.chapters, isEmpty);
      expect(zero.nextChapterStart(s(0)), isNull);
      expect(zero.remainingInBook(s(0)), Duration.zero);
    });
  });

  group('chapters', () {
    final t = threeFiles(
      chapters: [ch(0, 'A', 0, 50), ch(1, 'B', 50, 100), ch(2, 'C', 100, 210)],
    );

    test('lookup at edges', () {
      expect(t.chapterIndexAt(s(0)), 0);
      expect(t.chapterIndexAt(s(49.999)), 0);
      expect(t.chapterIndexAt(s(50)), 1); // boundary belongs to the later one
      expect(t.chapterIndexAt(s(209.999)), 2);
      expect(t.chapterIndexAt(s(210)), 2); // end belongs to the last
      expect(t.chapterIndexAt(s(-4)), 0);
      expect(t.chapterIndexAt(s(900)), 2);
      expect(t.chapterAt(s(75))!.title, 'B');
      expect(t.usesFallbackChapters, isFalse);
      expect(t.normalisations, isEmpty);
    });

    test('a chapter may span files', () {
      expect(t.chapterAt(s(150))!.title, 'C');
      expect(t.chapterAt(s(150))!.start, s(100));
    });

    test('next and previous chapter start', () {
      expect(t.nextChapterStart(s(10)), s(50));
      expect(t.nextChapterStart(s(50)), s(100));
      expect(t.nextChapterStart(s(150)), isNull);
      expect(t.previousChapterStart(s(10)), isNull);
      expect(t.previousChapterStart(s(50)), s(0));
      expect(t.previousChapterStart(s(150)), s(50));
    });

    test('position, duration and remaining in chapter', () {
      expect(t.positionInChapter(s(70)), s(20));
      expect(t.positionInChapter(s(50)), s(0));
      expect(t.chapterDurationAt(s(70)), s(50));
      expect(t.remainingInChapter(s(70)), s(30));
      expect(t.remainingInChapter(s(70), speed: 1.5), s(20));
      expect(t.remainingInChapter(s(210)), Duration.zero);
    });

    test('remaining time in the book at speeds', () {
      final long = BookTimeline(fileDurations: [s(3600)]);
      expect(long.remainingInBook(Duration.zero, speed: 2.0), s(1800));
      expect(long.remainingInBook(s(600), speed: 1.0), s(3000));
      expect(long.remainingInBook(s(0), speed: 0.5), s(7200));
      // Rounded to the nearest microsecond.
      expect(
        BookTimeline(fileDurations: [const Duration(microseconds: 10)])
            .remainingInBook(Duration.zero, speed: 3),
        const Duration(microseconds: 3),
      );
      // Bad speeds are treated as 1.0.
      expect(long.remainingInBook(s(0), speed: 0), s(3600));
      expect(long.remainingInBook(s(0), speed: -2), s(3600));
      expect(long.remainingInBook(s(0), speed: double.nan), s(3600));
      expect(long.remainingInBook(s(5000)), Duration.zero);
    });

    test('fromBook titles fallback chapters from file names', () {
      final book = PlayableBook(
        id: 'b',
        title: 'My Book',
        files: [
          PlayableFile(index: 0, location: '/x/Part 1.mp3', duration: s(10)),
          PlayableFile(index: 1, location: r'C:\y\Part 2.m4b', duration: s(5)),
        ],
      );
      final tl = BookTimeline.fromBook(book);
      expect([for (final c in tl.chapters) c.title], ['Part 1', 'Part 2']);
    });
  });

  group('chapter-less fallback', () {
    test('multi-file: one chapter per file titled from metadata', () {
      final t = threeFiles();
      expect(t.usesFallbackChapters, isTrue);
      expect(t.chapters.map((c) => c.title), ['one', 'two', 'three']);
      expect(t.chapters.map((c) => c.start), [s(0), s(60), s(180)]);
      expect(t.chapters.last.end, s(210));
      expect(t.chapterAt(s(60))!.title, 'two');
    });

    test('multi-file: missing titles become Part N; empty files skipped', () {
      final t = BookTimeline(
        fileDurations: [s(10), Duration.zero, s(10)],
        fileTitles: ['  ', null, 'Last'],
      );
      expect(t.chapters.map((c) => c.title), ['Part 1', 'Last']);
      expect(t.chapters.map((c) => c.index), [0, 1]);
    });

    test('single file: one chapter for the whole book', () {
      final t = BookTimeline(fileDurations: [s(100)], bookTitle: 'Dune');
      expect(t.chapters, hasLength(1));
      expect(t.chapters.single.title, 'Dune');
      expect(t.chapters.single.start, Duration.zero);
      expect(t.chapters.single.end, s(100));
      expect(t.nextChapterStart(s(5)), isNull);
      expect(
        BookTimeline(fileDurations: [s(1)]).chapters.single.title,
        'Chapter 1',
      );
    });

    test('unusable chapters fall back and say so', () {
      final t = BookTimeline(
        fileDurations: [s(100)],
        chapters: [ch(0, 'late', 500, 600)],
      );
      expect(t.usesFallbackChapters, isTrue);
      expect(
        t.normalisations.map((n) => n.kind),
        contains(TimelineNormalisationKind.chaptersDiscarded),
      );
    });
  });

  group('duration correction', () {
    test('longer: later files and chapters shift, offsets keep meaning', () {
      final t = threeFiles(
        chapters: [
          ch(0, 'A', 0, 50),
          ch(1, 'B', 50, 100),
          ch(2, 'C', 100, 210),
        ],
      );
      final c = t.withCorrectedDuration(0, s(70));
      expect(c.total, s(220));
      expect(c.fileStart(1), s(70));
      expect(c.toFilePosition(s(80)), FilePosition(1, s(10)));
      expect(c.fromFilePosition(1, s(10)), s(80));
      expect(c.fromFilePosition(0, s(55)), s(55)); // unchanged audio
      expect(c.chapters.map((x) => x.start), [s(0), s(50), s(110)]);
      expect(c.chapters.last.end, s(220));
      expect(c.chapterAt(s(65))!.title, 'B'); // B now runs to 110
      expect(t.total, s(210)); // original untouched
    });

    test('shorter: chapters in the removed tail are dropped', () {
      final t = threeFiles(
        chapters: [
          ch(0, 'A', 0, 20),
          ch(1, 'B', 20, 40),
          ch(2, 'C', 40, 60),
          ch(3, 'D', 60, 210),
        ],
      );
      final c = t.withCorrectedDuration(0, s(30));
      expect(c.total, s(180));
      expect(c.chapters.map((x) => x.title), ['A', 'B', 'D']);
      expect(c.chapters.map((x) => x.start), [s(0), s(20), s(30)]);
      expect(c.chapters.every((x) => x.end > x.start && x.index >= 0), isTrue);
      expect(c.chapters.map((x) => x.index), [0, 1, 2]);
      expect(c.chapters.last.end, c.total);
      expect(
        c.normalisations.map((n) => n.kind),
        containsAll([
          TimelineNormalisationKind.durationCorrected,
          TimelineNormalisationKind.chapterRemovedByCorrection,
        ]),
      );
      // Offset beyond the shortened file clamps to its end.
      expect(c.fromFilePosition(0, s(50)), s(30));
    });

    test('shorter last file drops chapters beyond the new total', () {
      final t = BookTimeline(
        fileDurations: [s(100)],
        chapters: [ch(0, 'A', 0, 50), ch(1, 'B', 50, 100)],
      );
      final c = t.withCorrectedDuration(0, s(40));
      expect(c.chapters.map((x) => x.title), ['A']);
      expect(c.chapters.single.end, s(40));
    });

    test('fallback chapters follow the corrected files', () {
      final c = threeFiles().withCorrectedDuration(1, s(100));
      expect(c.chapters.map((x) => x.start), [s(0), s(60), s(160)]);
      expect(c.usesFallbackChapters, isTrue);
    });

    test('unknown (zero) stored duration is filled in', () {
      final t = BookTimeline(fileDurations: [Duration.zero, s(10)]);
      final c = t.withCorrectedDuration(0, s(30));
      expect(c.total, s(40));
      expect(c.toFilePosition(s(35)), FilePosition(1, s(5)));
    });

    test('tiny differences and invalid input return the same timeline', () {
      final t = threeFiles();
      expect(identical(t.withCorrectedDuration(0, s(60.05)), t), isTrue);
      expect(identical(t.withCorrectedDuration(0, s(59.95)), t), isTrue);
      expect(identical(t.withCorrectedDuration(0, Duration.zero), t), isTrue);
      expect(identical(t.withCorrectedDuration(0, -s(4)), t), isTrue);
      expect(identical(t.withCorrectedDuration(9, s(4)), t), isTrue);
      expect(identical(t.withCorrectedDuration(-1, s(4)), t), isTrue);
      expect(identical(t.withCorrectedDuration(0, s(60.2)), t), isFalse);
    });

    test('corrections compose', () {
      final c = threeFiles()
          .withCorrectedDuration(0, s(70))
          .withCorrectedDuration(2, s(40));
      expect(c.total, s(230));
      expect(
        c.normalisations
            .where((n) => n.kind == TimelineNormalisationKind.durationCorrected)
            .length,
        2,
      );
    });
  });

  group('bad data', () {
    test('negative file duration counts as zero', () {
      final t = BookTimeline(fileDurations: [-s(5), s(10)]);
      expect(t.total, s(10));
      expect(
        t.normalisations.single.kind,
        TimelineNormalisationKind.negativeFileDuration,
      );
    });

    test('unsorted chapters are sorted and renumbered', () {
      final t = BookTimeline(
        fileDurations: [s(100)],
        chapters: [ch(0, 'B', 50, 100), ch(1, 'A', 0, 50)],
      );
      expect(t.chapters.map((c) => c.title), ['A', 'B']);
      expect(t.chapters.map((c) => c.index), [0, 1]);
      expect(
        t.normalisations.map((n) => n.kind),
        contains(TimelineNormalisationKind.chaptersReordered),
      );
    });

    test('overlapping chapters are cut at the next start', () {
      final t = BookTimeline(
        fileDurations: [s(100)],
        chapters: [ch(0, 'A', 0, 70), ch(1, 'B', 50, 100)],
      );
      expect(t.chapters[0].end, s(50));
      expect(
        t.normalisations.map((n) => n.kind),
        contains(TimelineNormalisationKind.chapterOverlap),
      );
    });

    test('gaps are absorbed by the previous chapter; first starts at 0', () {
      final t = BookTimeline(
        fileDurations: [s(100)],
        chapters: [ch(0, 'A', 10, 20), ch(1, 'B', 60, 100)],
      );
      expect(t.chapters[0].start, s(0));
      expect(t.chapters[0].end, s(60));
      expect(
        t.normalisations
            .where((n) => n.kind == TimelineNormalisationKind.chapterGap)
            .length,
        2,
      );
      expect(t.chapterAt(s(30))!.title, 'A');
    });

    test('chapters beyond the end, duplicates and negatives', () {
      final t = BookTimeline(
        fileDurations: [s(100)],
        chapters: [
          ch(0, 'neg', -5, 10),
          ch(1, 'dup', 0, 10),
          ch(2, 'B', 40, 60),
          ch(3, 'at-end', 100, 120),
          ch(4, 'far', 400, 500),
          ch(5, 'inverted', 70, 30),
        ],
      );
      expect(t.chapters.map((c) => c.title), ['neg', 'B', 'inverted']);
      expect(t.chapters.last.end, s(100));
      final kinds = t.normalisations.map((n) => n.kind).toSet();
      expect(
        kinds,
        containsAll([
          TimelineNormalisationKind.chapterStartClamped,
          TimelineNormalisationKind.chapterDuplicateStart,
          TimelineNormalisationKind.chapterBeyondEnd,
        ]),
      );
    });

    test('chapters without any files are dropped, never throw', () {
      final t = BookTimeline(
        fileDurations: const [],
        chapters: [ch(0, 'A', 0, 10)],
      );
      expect(t.chapters, isEmpty);
    });
  });

  group('properties (seed 42)', () {
    final rng = Random(42);
    for (var run = 0; run < 200; run++) {
      final files = rng.nextInt(7);
      final durations = [
        for (var i = 0; i < files; i++)
          rng.nextInt(4) == 0 ? Duration.zero : s(rng.nextInt(5000) / 10),
      ];
      final totalMs = durations.fold<int>(0, (a, d) => a + d.inMilliseconds);
      final chapters = [
        for (var i = 0; i < rng.nextInt(8); i++)
          ch(
            i,
            'c$i',
            (rng.nextInt(totalMs + 2000) - 500) / 1000,
            rng.nextInt(totalMs + 2000) / 1000,
          ),
      ];
      test('run $run', () {
        var t = BookTimeline(fileDurations: durations, chapters: chapters);
        if (files > 0 && rng.nextBool()) {
          t = t.withCorrectedDuration(
            rng.nextInt(files),
            s(rng.nextInt(6000) / 10),
          );
        }
        // Round trip is identity inside the book.
        Duration? lastPos;
        FilePosition? last;
        for (var k = 0; k <= 40; k++) {
          final pos = Duration(microseconds: t.total.inMicroseconds * k ~/ 40);
          final fp = t.toFilePosition(pos);
          expect(t.fromFilePosition(fp.index, fp.offset), pos);
          expect(fp.offset >= Duration.zero, isTrue);
          if (t.fileCount > 0) {
            expect(fp.offset <= t.fileDuration(fp.index), isTrue);
          }
          // Monotonic: later positions never map to an earlier place.
          if (last != null) {
            expect(pos >= lastPos!, isTrue);
            expect(
              fp.index > last.index ||
                  (fp.index == last.index && fp.offset >= last.offset),
              isTrue,
            );
          }
          lastPos = pos;
          last = fp;
        }
        // Chapters tile the book: contiguous, non-empty, indexed, ordered.
        if (t.total > Duration.zero) {
          expect(t.chapters, isNotEmpty);
          expect(t.chapters.first.start, Duration.zero);
          expect(t.chapters.last.end, t.total);
        }
        for (var i = 0; i < t.chapters.length; i++) {
          final c = t.chapters[i];
          expect(c.index, i);
          expect(c.end > c.start, isTrue);
          if (i > 0) expect(c.start, t.chapters[i - 1].end);
          expect(t.chapterIndexAt(c.start), i);
        }
        // Chapter index is monotonic over position.
        var prev = 0;
        for (var k = 0; k <= 40; k++) {
          final i = t.chapterIndexAt(
            Duration(microseconds: t.total.inMicroseconds * k ~/ 40),
          );
          if (i == null) continue;
          expect(i >= prev, isTrue);
          prev = i;
        }
      });
    }
  });
}
