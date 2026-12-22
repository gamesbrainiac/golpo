@Timeout(Duration(seconds: 30))
library;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../../support/chapter_matching_fixtures.dart';

final class _Fake implements AudioChapterLibrary {
  _Fake([this.facts]);
  AudioBookFacts? facts;
  Object? error;
  void Function()? onRead;

  @override
  Future<AudioBookFacts?> read(String bookId) async {
    onRead?.call();
    if (error != null) throw error!;
    return facts;
  }
}

Duration ms(int v) => Duration(milliseconds: v);

List<AudioFileFacts> files(
  List<int> durations, {
  String Function(int)? name,
}) => [
  for (var i = 0; i < durations.length; i++)
    AudioFileFacts(
      index: i,
      name: name?.call(i) ?? 'file${(i + 1).toString().padLeft(2, '0')}.mp3',
      duration: ms(durations[i]),
    ),
];

PlayableChapter ch(int i, String t, int s, int e) =>
    PlayableChapter(index: i, title: t, start: ms(s), end: ms(e));

Future<AudioChapterList> read(AudioBookFacts? facts) =>
    AudioChapterSource(_Fake(facts)).chaptersOf('b');

void main() {
  group('metadata', () {
    test('stored chapters are used with their offsets', () async {
      final r = await read(
        AudioBookFacts(
          title: 'T',
          files: files([3000, 3000]),
          chapters: [ch(0, 'One', 0, 2000), ch(1, 'Two', 2000, 6000)],
        ),
      );
      expect(r.origin, AudioChapterOrigin.metadata);
      expect(r.titlesSynthetic, isFalse);
      expect(r.chapters.map((c) => c.title), ['One', 'Two']);
      expect(r.chapters[1].start, ms(2000));
      expect(r.chapters[1].end, ms(6000));
      expect(r.repairs, 0);
    });

    test('one titled chapter in a one-file book is still metadata', () async {
      final r = await read(
        AudioBookFacts(
          title: 'T',
          files: files([5000]),
          chapters: [ch(0, 'Only', 0, 5000)],
        ),
      );
      expect(r.origin, AudioChapterOrigin.metadata);
      expect(r.chapters, hasLength(1));
    });

    test('out of order chapters are sorted and counted as repairs', () async {
      final r = await read(
        AudioBookFacts(
          title: 'T',
          files: files([6000]),
          chapters: [ch(0, 'B', 3000, 6000), ch(1, 'A', 0, 3000)],
        ),
      );
      expect(r.chapters.map((c) => c.title), ['A', 'B']);
      expect([for (final c in r.chapters) c.index], [0, 1]);
      expect(r.repairs, greaterThan(0));
    });

    test('overlap is cut, zero-length duplicate start dropped', () async {
      final r = await read(
        AudioBookFacts(
          title: 'T',
          files: files([6000]),
          chapters: [
            ch(0, 'A', 0, 5000),
            ch(1, 'B', 3000, 3000),
            ch(2, 'C', 3000, 6000),
          ],
        ),
      );
      expect(r.chapters.map((c) => c.title), ['A', 'B']);
      expect(r.chapters[0].end, ms(3000));
      expect(r.chapters[1].end, ms(6000));
    });

    test('duplicate titles are kept', () async {
      final r = await read(
        AudioBookFacts(
          title: 'T',
          files: files([6000]),
          chapters: [ch(0, 'Same', 0, 3000), ch(1, 'Same', 3000, 6000)],
        ),
      );
      expect(r.chapters.map((c) => c.title), ['Same', 'Same']);
      expect(r.titlesSynthetic, isFalse);
    });

    test('blank titles become Chapter N; all blank means synthetic', () async {
      final r = await read(
        AudioBookFacts(
          title: 'T',
          files: files([6000]),
          chapters: [ch(0, ' ', 0, 3000), ch(1, '', 3000, 6000)],
        ),
      );
      expect(r.chapters.map((c) => c.title), ['Chapter 1', 'Chapter 2']);
      expect(r.titlesSynthetic, isTrue);
      expect(r.origin, AudioChapterOrigin.metadata);
    });

    test('some blank titles are not synthetic', () async {
      final r = await read(
        AudioBookFacts(
          title: 'T',
          files: files([6000]),
          chapters: [ch(0, 'Intro', 0, 3000), ch(1, '', 3000, 6000)],
        ),
      );
      expect(r.titlesSynthetic, isFalse);
      expect(r.chapters[1].title, 'Chapter 2');
    });

    test('chapters beyond the book fall through to files', () async {
      final r = await read(
        AudioBookFacts(
          title: 'T',
          files: files([1000, 1000]),
          chapters: [ch(0, 'Late', 9000, 9500)],
        ),
      );
      expect(r.origin, AudioChapterOrigin.files);
    });
  });

  group('files as chapters', () {
    test('one chapter per file with cumulative offsets', () async {
      final r = await read(
        AudioBookFacts(title: 'T', files: files([1000, 2000, 3000])),
      );
      expect(r.origin, AudioChapterOrigin.files);
      expect(r.titlesSynthetic, isTrue);
      expect(r.offsetsKnown, isTrue);
      expect(r.chapters.map((c) => c.title), ['file01', 'file02', 'file03']);
      expect(r.chapters.map((c) => c.start), [ms(0), ms(1000), ms(3000)]);
      expect(r.chapters.map((c) => c.end), [ms(1000), ms(3000), ms(6000)]);
    });

    test('files are read in index order', () async {
      final f = files([1000, 2000, 3000]).reversed.toList();
      final r = await read(AudioBookFacts(title: 'T', files: f));
      expect(r.chapters.map((c) => c.title), ['file01', 'file02', 'file03']);
    });

    test('directories and extensions are not part of the title', () async {
      final r = await read(
        AudioBookFacts(
          title: 'T',
          files: files([1000, 1000], name: (i) => 'Disc 1/Track ${i + 1}.m4b'),
        ),
      );
      expect(r.chapters.map((c) => c.title), ['Track 1', 'Track 2']);
    });

    test('blank file name gives Part N', () async {
      final r = await read(
        AudioBookFacts(
          title: 'T',
          files: files([1000, 1000], name: (i) => ''),
        ),
      );
      expect(r.chapters.map((c) => c.title), ['Part 1', 'Part 2']);
    });

    test(
      'a file with unknown duration is skipped like the player does',
      () async {
        final r = await read(
          AudioBookFacts(title: 'T', files: files([1000, 0, 3000])),
        );
        expect(r.origin, AudioChapterOrigin.files);
        expect(r.chapters.map((c) => c.title), ['file01', 'file03']);
        expect(r.skippedFiles, 1);
        expect(r.offsetsKnown, isTrue);
      },
    );

    test('all durations unknown: files with null offsets', () async {
      final r = await read(AudioBookFacts(title: 'T', files: files([0, 0, 0])));
      expect(r.origin, AudioChapterOrigin.files);
      expect(r.chapters, hasLength(3));
      expect(r.offsetsKnown, isFalse);
      expect(r.chapters.every((c) => c.start == null && c.end == null), isTrue);
      expect(r.titlesSynthetic, isTrue);
    });
  });

  group('whole book', () {
    test(
      'one file without chapters is one chapter titled by the book',
      () async {
        final r = await read(
          AudioBookFacts(
            title: 'Great Book',
            files: files([39600000], name: (_) => 'whole-book.m4b'),
          ),
        );
        expect(r.origin, AudioChapterOrigin.wholeBook);
        expect(r.chapters, hasLength(1));
        expect(r.chapters.single.title, 'Great Book');
        expect(r.chapters.single.start, ms(0));
        expect(r.chapters.single.end, ms(39600000));
        expect(r.titlesSynthetic, isTrue);
      },
    );

    test('unknown duration, blank book title', () async {
      final r = await read(AudioBookFacts(title: ' ', files: files([0])));
      expect(r.origin, AudioChapterOrigin.wholeBook);
      expect(r.chapters.single.title, 'Chapter 1');
      expect(r.offsetsKnown, isFalse);
      expect(r.chapters.single.end, isNull);
    });
  });

  group('typed outcomes', () {
    test('unknown book', () async {
      final r = await read(null);
      expect(r.outcome, AudioChaptersOutcome.unknownBook);
      expect(r.chapters, isEmpty);
      expect(r.isReady, isFalse);
    });

    test('no files', () async {
      final r = await read(const AudioBookFacts(title: 'T', files: []));
      expect(r.outcome, AudioChaptersOutcome.noFiles);
    });

    test('a throwing library is unreadable', () async {
      final lib = _Fake()..error = StateError('gone');
      final r = await AudioChapterSource(lib).chaptersOf('b');
      expect(r.outcome, AudioChaptersOutcome.unreadable);
    });
  });

  group('limits', () {
    test('thousands of files are cut at the limit', () async {
      const n = AudioChapterLimits.maxChapters + 50;
      final r = await read(
        AudioBookFacts(title: 'T', files: files(List.filled(n, 1000))),
      );
      expect(r.chapters, hasLength(AudioChapterLimits.maxChapters));
      expect(r.truncated, isTrue);
    });

    test('a book at the limit is not truncated', () async {
      final r = await read(
        AudioBookFacts(
          title: 'T',
          files: files(List.filled(AudioChapterLimits.maxChapters, 1000)),
        ),
      );
      expect(r.truncated, isFalse);
    });
  });

  group('fixtures', () {
    for (final name in ['files-as-chapters', 'single-file-no-chapters']) {
      test('$name audio side from an equivalent library', () async {
        final fx = loadChapterMatchingFixture(name);
        final audio = (fx['audio']! as List).cast<Map<String, Object?>>();
        final isFiles = audio.first['source'] == 'file';
        final r = await read(
          AudioBookFacts(
            title: audio.first['title']! as String,
            files: [
              for (var i = 0; i < audio.length; i++)
                AudioFileFacts(
                  index: i,
                  name: isFiles
                      ? audio[i]['title']! as String
                      : 'whole-book.m4b',
                  duration: ms(audio[i]['durationMs']! as int),
                ),
            ],
          ),
        );
        expect(
          r.origin,
          isFiles ? AudioChapterOrigin.files : AudioChapterOrigin.wholeBook,
        );
        expect(r.titlesSynthetic, isTrue);
        expect(r.chapters, hasLength(audio.length));
        var at = 0;
        for (var i = 0; i < audio.length; i++) {
          final d = audio[i]['durationMs']! as int;
          expect(r.chapters[i].start, ms(at));
          at += d;
          expect(r.chapters[i].end, ms(at));
          if (isFiles) {
            expect(
              '${audio[i]['title']}',
              startsWith(r.chapters[i].title),
              reason: 'title is the file name without its extension',
            );
          }
        }
      });
    }
  });

  group('over the real repositories', () {
    late LibraryDatabase db;
    late DriftLibraryRepository repo;
    late AudioChapterSource source;

    setUp(() {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      db = LibraryDatabase(NativeDatabase.memory());
      repo = DriftLibraryRepository(db);
      source = AudioChapterSource(LibraryAudioChapterLibrary(repo));
    });
    tearDown(() => db.close());

    test('files without chapters', () async {
      final book = await repo.createBook(
        NewBook(
          title: 'Twelve',
          files: [
            for (var i = 1; i <= 12; i++)
              NewBookFile(
                relativePath: 'file${i.toString().padLeft(2, '0')}.mp3',
                durationMs: 600000 + i * 1000,
              ),
          ],
        ),
      );
      final r = await source.chaptersOf(book.id);
      expect(r.origin, AudioChapterOrigin.files);
      expect(r.chapters, hasLength(12));
      expect(r.chapters.first.title, 'file01');
      expect(r.chapters.first.start, ms(0));
    });

    test('stored chapters', () async {
      final book = await repo.createBook(
        const NewBook(
          title: 'B',
          files: [NewBookFile(relativePath: 'a.m4b', durationMs: 6000)],
          chapters: [
            NewBookChapter(title: 'One', startMs: 0, endMs: 3000),
            NewBookChapter(title: 'Two', startMs: 3000, endMs: 6000),
          ],
        ),
      );
      final r = await source.chaptersOf(book.id);
      expect(r.origin, AudioChapterOrigin.metadata);
      expect(r.chapters.map((c) => c.title), ['One', 'Two']);
    });

    test('a missing book is unknownBook', () async {
      final r = await source.chaptersOf('nope');
      expect(r.outcome, AudioChaptersOutcome.unknownBook);
    });

    test('a book deleted after it was listed is unknownBook', () async {
      final book = await repo.createBook(
        const NewBook(
          title: 'B',
          files: [NewBookFile(relativePath: 'a.m4b', durationMs: 6000)],
        ),
      );
      await repo.delete(book.id);
      final r = await source.chaptersOf(book.id);
      expect(r.outcome, AudioChaptersOutcome.unknownBook);
    });
  });
}
