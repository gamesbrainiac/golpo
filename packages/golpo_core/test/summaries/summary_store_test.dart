// Storing, reusing and removing summaries (add-book-summaries design D8).
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/companion_link_world.dart';

/// A model that counts how often it is asked.
final class _Maker {
  int calls = 0;
  Future<void> Function()? meanwhile;

  Future<MadeSummary> call() async {
    calls++;
    await meanwhile?.call();
    return MadeSummary(text: 'Summary $calls', model: 'model-$calls');
  }
}

const _place = SummaryPlace(audioChapter: 5, textChapter: 6, blockEnd: 12);
const _story = SummarySubject.storySoFar();

void main() {
  late CompanionLinkWorld world;
  late SummaryStore store;
  late String book;
  late String textId;
  late _Maker maker;
  final now = DateTime(2026, 12, 29, 21, 30, 15);

  setUp(() async {
    world = CompanionLinkWorld.create();
    store = SummaryStore(world.db, clock: () => now);
    book = await world.addBook('Dracula');
    final file = await world.pick('book.txt', utf8.encode('A text.'));
    await world.service
        .link(file, bookId: book, sourceKind: TextSourceKind.device)
        .outcome;
    textId = (await world.service.linkOf(book))!.id;
    maker = _Maker();
  });
  tearDown(() => world.dispose());

  SummaryBasis basis({SummaryPlace reaches = _place, String text = 'heard'}) =>
      SummaryBasis(
        textId: textId,
        reaches: reaches,
        fingerprint: SummaryBasis.fingerprintOf([text]),
      );

  Future<String> obtain(
    SummarySubject subject, {
    SummaryBasis? from,
    bool again = false,
  }) async => (await store.obtain(
    book,
    subject,
    from ?? basis(),
    maker.call,
    again: again,
  )).text;

  test('the same is not made twice, and keeps what its label needs', () async {
    expect(await obtain(_story), 'Summary 1');
    expect(await obtain(_story), 'Summary 1');
    final s = (await SummaryStore(world.db).read(book, _story))!;
    expect(
      (s.model, s.reaches, s.createdAt, s.text),
      ('model-1', _place, now, 'Summary 1'),
    );
    expect(maker.calls, 1);
  });

  test('gone on, another text or matching, or asked for: a new one takes its '
      'place', () async {
    await obtain(_story);
    const further = SummaryPlace(audioChapter: 5, textChapter: 6, blockEnd: 13);
    expect(await obtain(_story, from: basis(reaches: further)), 'Summary 2');
    expect(await obtain(_story, from: basis(reaches: further)), 'Summary 2');
    // Back at the start: the stored one would tell too much.
    expect(await obtain(_story), 'Summary 3');
    expect(await obtain(_story, from: basis(text: 'other')), 'Summary 4');
    expect(
      await obtain(_story, from: basis(text: 'other'), again: true),
      'Summary 5',
    );
    expect(await store.all(book), hasLength(1));
  });

  test('when making one fails the stored one stays', () async {
    await obtain(_story);
    maker.meanwhile = () => throw StateError('server');
    await expectLater(obtain(_story, again: true), throwsStateError);
    expect((await store.read(book, _story))!.text, 'Summary 1');
  });

  test('subjects are apart; a name counts however it is written', () async {
    await obtain(SummarySubject.chapter(3));
    await obtain(SummarySubject.chapter(4));
    await obtain(SummarySubject.character('Dr. Bull '));
    await obtain(SummarySubject.place('Bull'));
    expect(await obtain(SummarySubject.character('dr bull')), 'Summary 3');
    final all = await store.all(book);
    expect(
      {
        for (final s in all)
          (s.subject.kind, s.subject.textChapter, s.subject.name),
      },
      {
        (SummaryKind.chapter, 3, null),
        (SummaryKind.chapter, 4, null),
        (SummaryKind.character, null, 'Dr. Bull'),
        (SummaryKind.place, null, 'Bull'),
      },
    );
    await store.remove(book, SummarySubject.place('BULL'));
    expect(await store.all(book), hasLength(3));
  });

  group('removed with', () {
    setUp(() => obtain(_story));

    for (final choice in UnlinkChoice.values) {
      test('the text (${choice.name}), not what was played', () async {
        final progress = DriftProgressStore(world.db);
        await progress.setPosition(book, 9, played: const [PlayedSpan(0, 9)]);
        await progress.flush();
        await world.service.unlink(book, choice: choice);
        expect(await store.all(book), isEmpty);
        expect(await progress.playedSpans(book), const [PlayedSpan(0, 9)]);
      });
    }

    test('a text that is replaced', () async {
      final file = await world.pick('new.txt', utf8.encode('Another.'));
      await world.service
          .link(
            file,
            bookId: book,
            sourceKind: TextSourceKind.device,
            replace: true,
          )
          .outcome;
      expect((await world.service.linkOf(book))!.id, isNot(textId));
      expect(await store.all(book), isEmpty);
    });

    test('the book', () async {
      await DriftLibraryRepository(world.db).delete(book);
      expect(await world.db.select(world.db.bookSummaries).get(), isEmpty);
    });
  });

  test('one that is finished after its text went is not stored', () async {
    maker.meanwhile = () async {
      await world.service.unlink(book, choice: UnlinkChoice.keepFile);
    };
    expect(await obtain(_story), 'Summary 1');
    expect(await store.all(book), isEmpty);
  });

  test('an error holds neither name nor summary', () async {
    await world.db.customStatement(
      'CREATE TRIGGER no BEFORE INSERT ON book_summaries '
      "BEGIN SELECT RAISE(ABORT, 'no'); END",
    );
    try {
      await obtain(SummarySubject.character('Mina Harker'));
      fail('stored');
    } on LibraryException catch (e) {
      expect(e.kind, LibraryErrorKind.writeFailed);
      expect('$e', isNot(anyOf(contains('Mina'), contains('Summary 1'))));
    }
    final s = await SummaryStore(world.db)
        .read(book, SummarySubject.character('Mina'));
    expect(s, isNull);
  });

  test('the fingerprint tells paragraphs apart', () {
    String of(List<String> p) => SummaryBasis.fingerprintOf(p);
    expect(of(['a', 'b']), of(['a', 'b']));
    expect({
      of([]),
      of(['']),
      of(['ab']),
      of(['a', 'b']),
      of(['b', 'a']),
      of(['a', 'b', '']),
    }, hasLength(6));
  });
}
