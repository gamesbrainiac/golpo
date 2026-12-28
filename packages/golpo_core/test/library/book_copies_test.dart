@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/book_copies_world.dart';

void main() {
  const names = [
    'The House', 'A Letter', 'Rain', 'The Bridge', //
    'Two Brothers', 'The Fair', 'Winter', 'Home',
  ];

  BookCopies? find(List<CopyFile> files) => findBookCopies(detailsOf(files));

  group('copies are found', () {
    test('the two files seen on the device', () {
      final files = seenFiles();
      expect(files[0].durationMs, 84384031);
      expect(files[1].durationMs, 84377504);
      for (var i = 0; i < 113; i++) {
        expect(
          (files[0].lengths[i] - files[1].lengths[i]).abs(),
          lessThanOrEqualTo(1100),
        );
      }
      final found = find(files)!;
      expect(found.copies, hasLength(2));
      expect([for (final c in found.copies) c.format], ['M4B', 'M4B']);
      expect(
        [for (final c in found.copies) c.sizeBytes],
        [1340420800, 1309227657],
      );
      expect(
        [for (final c in found.copies) c.durationMs],
        [84384031, 84377504],
      );
      expect([for (final c in found.copies) c.chapters.length], [113, 113]);
      expect(found.suggested, 0);
      expect(found.suggestionReason, CopySuggestionReason.larger);
      expect(found.freedBytes(0), 1309227657);
    });

    test('a folder of files beside one file, in both orders', () {
      final lengths = shortLengths(12);
      final one = CopyFile('book.m4b', lengths);
      final folder = [
        for (var i = 0; i < 12; i++)
          CopyFile('$i.mp3', [lengths[i] + 40], titles: ['Chapter ${i + 1}']),
      ];
      final after = find([one, ...folder])!;
      expect([for (final c in after.copies) c.files.length], [1, 12]);
      expect(after.copies[1].format, 'MP3');
      expect(after.suggestionReason, CopySuggestionReason.first);
      expect(
        [
          for (final c in find([...folder, one])!.copies) c.files.length,
        ],
        [12, 1],
      );
    });

    test('three and four copies are counted as such', () {
      for (final n in [3, 4]) {
        final found = find([
          for (var i = 0; i < n; i++) CopyFile('$i.m4b', shortLengths()),
        ]);
        expect(found!.copies, hasLength(n));
      }
    });

    test('titles that differ only in case, accents and spaces', () {
      final found = find([
        CopyFile('a.m4b', shortLengths(), titles: names),
        CopyFile(
          'b.m4b',
          shortLengths(),
          titles: [for (final n in names) ' ${n.toUpperCase()} '],
        ),
      ]);
      expect(found, isNotNull);
    });

    test('silence at the end of the first file', () {
      final found = find([
        CopyFile('a.m4b', shortLengths(), silenceMs: 5000),
        CopyFile('b.m4b', shortLengths()),
      ]);
      expect(found!.copies[1].startMs, found.copies[0].durationMs);
    });
  });

  group('look-alikes are not reported', () {
    final other = [for (final l in shortLengths()) l + 2500];

    test('two real halves of alike length', () {
      expect(
        find([
          CopyFile('a.m4b', shortLengths(), titles: names),
          CopyFile(
            'b.m4b',
            shortLengths(),
            titles: [for (var i = 9; i < 17; i++) 'Chapter $i'],
          ),
        ]),
        isNull,
      );
    });

    test('"Part 1" and "Part 2" as one chapter per file', () {
      expect(
        find([
          CopyFile('1.mp3', [3600000], titles: ['Part 1']),
          CopyFile('2.mp3', [3600000], titles: ['Part 2']),
        ]),
        isNull,
      );
      expect(
        find([
          for (var i = 0; i < 20; i++)
            CopyFile('$i.mp3', [600000 + i], titles: ['Part ${i + 1}']),
        ]),
        isNull,
      );
    });

    test('files that each count "Chapter 1" to "Chapter n"', () {
      final a = SeenCopies.firstLengths();
      expect(
        find([CopyFile('1.m4b', a), CopyFile('2.m4b', a.reversed.toList())]),
        isNull,
      );
      // One chapter out of 113 is enough to say nothing.
      final almost = [...a]..[60] += 2001;
      expect(find([CopyFile('1.m4b', a), CopyFile('2.m4b', almost)]), isNull);
    });

    test('a series in one download', () {
      expect(
        find([
          for (var book = 0; book < 3; book++)
            CopyFile('$book.m4b', [
              for (final l in shortLengths()) l + book * 9000,
            ]),
        ]),
        isNull,
      );
    });

    test('files cut into equal pieces, and lessons of one length', () {
      final equal = [for (var i = 0; i < 40; i++) 600000];
      expect(
        find([CopyFile('1.m4b', equal), CopyFile('2.m4b', equal)]),
        isNull,
      );
      // Two lengths in turn, and a short last piece.
      final two = [for (var i = 0; i < 40; i++) i.isEven ? 600000 : 300000]
        ..last = 12345;
      expect(find([CopyFile('1.m4b', two), CopyFile('2.m4b', two)]), isNull);
    });

    test('no chapter titles, no chapters, too few chapters', () {
      final blank = [for (final _ in names) '  '];
      expect(
        find([
          CopyFile('a.m4b', shortLengths(), titles: blank),
          CopyFile('b.m4b', shortLengths(), titles: blank),
        ]),
        isNull,
      );
      expect(find([CopyFile('a.m4b', []), CopyFile('b.m4b', [])]), isNull);
      expect(
        find([
          CopyFile('a.m4b', shortLengths(4)),
          CopyFile('b.m4b', shortLengths(4)),
        ]),
        isNull,
      );
    });

    test('every chapter more than two seconds off', () {
      expect(
        find([CopyFile('a.m4b', shortLengths()), CopyFile('b.m4b', other)]),
        isNull,
      );
    });

    test('something else beside the copies', () {
      expect(
        find([
          CopyFile('a.m4b', shortLengths()),
          CopyFile('b.m4b', shortLengths()),
          CopyFile('bonus.mp3', [90000], titles: ['Interview']),
        ]),
        isNull,
      );
    });

    test('one file that repeats its chapters has no border', () {
      expect(
        find([
          CopyFile(
            'a.m4b',
            [...shortLengths(), ...shortLengths()],
            titles: [...names, ...names],
          ),
          CopyFile('b.m4b', [1000], titles: ['End']),
        ]),
        isNull,
      );
    });

    test('a file of unknown length', () {
      final d = detailsOf([
        CopyFile('a.m4b', shortLengths()),
        CopyFile('b.m4b', shortLengths()),
      ]);
      expect(
        findBookCopies(
          BookDetails(
            book: d.book,
            chapters: d.chapters,
            files: [
              d.files[0],
              const BookFile(
                id: 'x',
                index: 1,
                relativePath: 'b.m4b',
                durationMs: 0,
                sizeBytes: 1,
              ),
            ],
          ),
        ),
        isNull,
      );
    });
  });

  group('positions', () {
    final a = shortLengths();
    final b = [for (final l in a) l - 1000];
    final found = find([CopyFile('a.m4b', a), CopyFile('b.m4b', b)])!;
    final aStart5 = found.copies[0].chapters[4].startMs;
    final bStart5 = found.copies[1].chapters[4].startMs;
    final total = found.copies[1].endMs;

    test('keep the chapter and the offset, in both directions', () {
      expect(found.mapPosition(bStart5 + 90000, kept: 0), aStart5 + 90000);
      expect(
        found.mapPosition(aStart5 + 90000, kept: 1),
        bStart5 - found.copies[1].startMs + 90000,
      );
    });

    test('stay in the kept copy, moved to its start', () {
      expect(found.mapPosition(aStart5, kept: 0), aStart5);
      expect(
        found.mapPosition(bStart5 + 7, kept: 1),
        bStart5 + 7 - found.copies[1].startMs,
      );
    });

    test('never leave the chapter when the kept one is shorter', () {
      final end = found.copies[0].chapters[4].endMs;
      final mapped = found.mapPosition(end - 1, kept: 1);
      expect(
        mapped,
        found.copies[1].chapters[4].endMs - 1 - found.copies[0].durationMs,
      );
    });

    test('the ends', () {
      expect(found.mapPosition(0, kept: 1), 0);
      expect(found.mapPosition(total, kept: 0), found.copies[0].durationMs);
      expect(
        found.mapPosition(total + 99, kept: 1),
        found.copies[1].durationMs,
      );
    });
  });
}
