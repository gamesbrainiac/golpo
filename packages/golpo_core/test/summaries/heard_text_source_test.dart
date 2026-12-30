// The heard text of a book in the library, from the stored chapters, matches
// and points (add-book-summaries 3.1).
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/companion_link_world.dart';

const _chapterMs = 600000;

final class _Played implements PlayedAudio {
  List<PlayedSpan> spans = const [];

  @override
  Future<List<PlayedSpan>> playedSpans(String bookId) async => spans;
}

/// Three chapters of ten paragraphs of 100 words.
final _text = [
  for (var c = 1; c <= 3; c++) ...[
    'CHAPTER $c',
    for (var p = 0; p < 10; p++)
      'Chapter$c paragraph$p ${List.filled(97, 'word').join(' ')} end.',
  ],
].join('\n\n\n');

void main() {
  late CompanionLinkWorld world;
  late ChapterMatcher matcher;
  late HeardTextSource source;
  late String book;
  final played = _Played();

  setUp(() async {
    world = CompanionLinkWorld.create(realConverter: productionTextConverter());
    final db = world.db;
    book = await world.addBook('Dracula');
    // Three files of ten minutes, no chapters of their own.
    for (var i = 0; i < 3; i++) {
      await db
          .into(db.bookParts)
          .insert(
            BookPartsCompanion.insert(
              id: 'f$i',
              bookId: book,
              partIndex: i,
              relativePath: 'Chapter ${i + 1}.mp3',
              durationMs: const Value(_chapterMs),
              sizeBytes: const Value(1),
            ),
          );
    }
    final opener = world.newOpener();
    final audio = AudioChapterSource(
      LibraryAudioChapterLibrary(DriftLibraryRepository(db)),
    );
    matcher = ChapterMatcher(
      database: db,
      audio: audio,
      texts: OpenerTextChapterTitles(opener),
      words: OpenerTextChapterWords(opener),
    );
    source = HeardTextSource(
      linkOf: world.service.linkOf,
      opener: opener,
      audio: audio,
      matcher: matcher,
      estimates: ChapterEstimateSource(db),
      played: played,
    );
  });
  tearDown(() => world.dispose());

  Future<void> link() async {
    final file = await world.pick('book.txt', utf8.encode(_text));
    final out = await world.service
        .link(file, bookId: book, sourceKind: TextSourceKind.device)
        .outcome;
    expect(out, isA<CompanionLinked>());
  }

  /// "chapter1: 10" for ten heard paragraphs of chapter 1.
  Future<List<String>> heard() async {
    final text = (await source.of(book))!;
    return [
      for (final s in text.plan.sections)
        'chapter${s.audioChapter + 1}: ${[for (final p in (await text.paragraphsOf(s))!)
          if (p.startsWith('Chapter')) p.split(' ').first.toLowerCase()].join(' ')}',
    ];
  }

  test('a book without a text', () async {
    expect(await source.of(book), isNull);
  });

  test('played files give their text, a position alone gives none', () async {
    await link();
    await DriftProgressStore(world.db).markFinished(book);
    played.spans = const [];
    expect((await source.of(book))!.plan.isEmpty, isTrue);

    played.spans = const [PlayedSpan(0, _chapterMs + _chapterMs ~/ 2)];
    expect(await heard(), [
      'chapter1: ${List.filled(10, 'chapter1').join(' ')}',
      'chapter2: ${List.filled(4, 'chapter2').join(' ')}',
    ]);
  });

  test('a changed match and a correction count at once', () async {
    await link();
    played.spans = const [PlayedSpan(0, _chapterMs + _chapterMs ~/ 2)];
    expect(await heard(), hasLength(2));

    final index = (await source.of(book))!;
    expect(index.plan.sections.last.blocks.single.$1, 0);
    // At 5:00 the listener marks a place two paragraphs further back.
    final words = (await world.newOpener().storedWordIndex(
      (await world.service.linkOf(book))!.id,
    ))!;
    final chapter = words.chapters[index.plan.sections.last.textChapter];
    await CorrectionPointStore(world.db).add(
      bookId: book,
      audioChapter: 1,
      audioMs: _chapterMs ~/ 2,
      word: 250,
      chapter: chapter,
      durationMs: _chapterMs,
    );
    expect(
      (await heard()).last,
      'chapter2: ${List.filled(2, 'chapter2').join(' ')}',
    );

    await matcher.setNoMatch(book, 1);
    expect(await heard(), hasLength(1));
    expect((await source.of(book))!.plan.leftOut, {1: LeftOutReason.noText});
  });
}
