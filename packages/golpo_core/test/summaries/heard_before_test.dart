// Whether to ask about a book that was begun before, and up to where
// (add-book-summaries design D16).
@Timeout(Duration(seconds: 30))
library;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

const _chapter = 600000;

void main() {
  late LibraryDatabase db;
  late DriftProgressStore progress;
  late HeardBefore before;
  late String book;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = LibraryDatabase(NativeDatabase.memory());
    final repo = DriftLibraryRepository(db);
    progress = DriftProgressStore(db);
    before = HeardBefore(
      progress: progress,
      audio: AudioChapterSource(LibraryAudioChapterLibrary(repo)),
    );
    book = (await repo.createBook(
      NewBook(
        title: 'A',
        files: [
          for (var i = 1; i <= 10; i++)
            NewBookFile(relativePath: 'Part $i.mp3', durationMs: _chapter),
        ],
      ),
    )).id;
  });
  tearDown(() => db.close());

  Future<void> at(int ms, [List<PlayedSpan> played = const []]) async {
    await progress.setPosition(book, ms, played: played);
    await progress.flush();
  }

  /// The end of the question and its chapter, or null.
  Future<(int, int?)?> asked() async {
    final q = await before.questionFor(book);
    return q == null ? null : (q.upToMs, q.chapter?.index);
  }

  test('a position without played audio is asked about, once', () async {
    await at(4 * _chapter + 1000);
    expect(await asked(), (4 * _chapter + 1000, 4));
    await before.answer((await before.questionFor(book))!, heard: false);
    expect(await asked(), isNull);
    expect(await progress.playedSpans(book), isEmpty);
    await at(6 * _chapter);
    expect(await asked(), isNull);

    await progress.resetProgress(book);
    expect(await asked(), isNull, reason: 'nothing was begun');
    await at(2 * _chapter);
    expect(await asked(), (2 * _chapter, 1));
  });

  test('a yes counts as heard up to the place that was asked about', () async {
    await at(4 * _chapter);
    final question = (await before.questionFor(book))!;
    await at(5 * _chapter, const [PlayedSpan(4 * _chapter, 5 * _chapter)]);
    await before.answer(question, heard: true);
    expect(await progress.playedSpans(book), const [
      PlayedSpan(0, 5 * _chapter),
    ]);
    expect(await asked(), isNull);
  });

  test('listening since then is not asked about', () async {
    const start = 3 * _chapter + 5000;
    await at(5 * _chapter, const [PlayedSpan(start, 5 * _chapter)]);
    expect(await asked(), (start, 3));
  });

  test(
    'nothing to ask: new, heard from the start, or skipped a little',
    () async {
      expect(await asked(), isNull);
      await at(60000);
      expect(await asked(), isNull);
      await at(3 * _chapter, const [PlayedSpan(0, 3 * _chapter)]);
      expect(await asked(), isNull);
      // A skip of 30 seconds just now, and going back to an early place.
      await at(3 * _chapter + 30000);
      expect(await asked(), isNull);
      await at(_chapter);
      expect(await asked(), isNull);
    },
  );

  test('a finished book is asked about to its last chapter', () async {
    await progress.markFinished(book);
    expect(await asked(), (10 * _chapter, 9));
  });

  test('a book that is gone', () async {
    expect(await before.questionFor('gone'), isNull);
  });
}
