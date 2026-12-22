// Tests of the reading position store and saver (add-companion-texts task
// 2.11): debounce, flush events, coalescing, failure and retry, clamping,
// per-book isolation and the link lifecycle (keep, relink, replace, delete).
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:test/test.dart';

import '../support/companion_link_world.dart';

late CompanionLinkWorld _w;
late FakeClock _clock;
late ReadingPositionStore _store;

Future<CompanionTextLink> _link(
  String bookId, {
  bool replace = false,
  String title = 'The Sample',
}) async {
  _w.converter.title = title;
  final source = await _w.pick('b.epub', _w.fixture('sample-book.epub'));
  final outcome = await _w.service
      .link(source, bookId: bookId, replace: replace)
      .outcome;
  expect(outcome, isA<CompanionLinked>(), reason: '$outcome');
  return (outcome as CompanionLinked).link;
}

const _here = TextLocation(chapterIndex: 5, blockIndex: 39, charOffset: 12);

TextManifest _manifest(List<int> blockCounts) => TextManifest(
  converterVersion: 2,
  chapters: [
    for (var i = 0; i < blockCounts.length; i++)
      TextChapterRef(id: 'c$i', title: 'C$i', blockCount: blockCounts[i]),
  ],
);

/// A store whose writes can fail and are counted.
final class _CountingStore extends ReadingPositionStore {
  _CountingStore(LibraryDatabase db, Clock clock)
    : super(database: db, clock: clock);

  final writes = <TextLocation>[];
  var failing = false;
  Completer<void>? gate;
  var inFlight = 0;
  var maxInFlight = 0;

  @override
  Future<bool> write(String bookId, String textId, TextLocation l) async {
    inFlight++;
    if (inFlight > maxInFlight) maxInFlight = inFlight;
    try {
      await gate?.future;
      if (failing) throw StateError('disk full');
      writes.add(l);
      return await super.write(bookId, textId, l);
    } finally {
      inFlight--;
    }
  }
}

void main() {
  setUp(() {
    _w = CompanionLinkWorld.create();
    _clock = FakeClock();
    _store = ReadingPositionStore(database: _w.db, clock: _clock);
  });
  tearDown(() => _w.dispose());

  group('store', () {
    test('writes and reads a position of the linked text', () async {
      final book = await _w.addBook('Dracula');
      final text = await _link(book);

      expect(await _store.read(book, text.id), isNull);
      expect(await _store.write(book, text.id, _here), isTrue);

      expect(await _store.read(book, text.id), _here);
      final again = ReadingPositionStore(database: _w.db);
      expect(await again.read(book, text.id), _here, reason: 'survives');
    });

    test('ignores a text that is not the book\'s linked text', () async {
      final book = await _w.addBook('Dracula');
      await _link(book);

      expect(await _store.write(book, 'other-text', _here), isFalse);
      expect((await _w.bookData(book)).positions, 0);
      expect(await _store.read(book, 'other-text'), isNull);
    });

    test('positions are per book', () async {
      final a = await _w.addBook('Dracula');
      final b = await _w.addBook('Carmilla');
      final ta = await _link(a);
      final tb = await _link(b, title: 'Other');
      const second = TextLocation(chapterIndex: 1, blockIndex: 2);

      await _store.write(a, ta.id, _here);
      await _store.write(b, tb.id, second);

      expect(await _store.read(a, ta.id), _here);
      expect(await _store.read(b, tb.id), second);
      await _store.clear(a);
      expect(await _store.read(a, ta.id), isNull);
      expect(await _store.read(b, tb.id), second);
    });

    test(
      'saved-while-free is a mark beside the position, gone with it',
      () async {
        final a = await _w.addBook('A');
        final text = await _link(a);
        expect(await _store.savedWhileFree(a), isFalse);
        await _store.write(a, text.id, _here);
        await _store.setSavedWhileFree(a, free: true);
        expect(await _store.savedWhileFree(a), isTrue);
        await _store.setSavedWhileFree(a, free: false);
        expect(await _store.savedWhileFree(a), isFalse);
        await _store.setSavedWhileFree(a, free: true);
        await _store.clear(a);
        expect(await _store.savedWhileFree(a), isFalse);
      },
    );

    test('restore gives the start when nothing is saved', () async {
      final book = await _w.addBook('Dracula');
      final text = await _link(book);

      expect(
        await _store.restore(book, text.id, manifest: _manifest([3])),
        TextLocation.start,
      );
    });

    group('clamping', () {
      late String book;
      late CompanionTextLink text;
      setUp(() async {
        book = await _w.addBook('Dracula');
        text = await _link(book);
      });

      Future<TextLocation> restored(
        TextLocation saved,
        List<int> counts, {
        Map<int, String>? firstBlocks,
      }) async {
        await _store.write(book, text.id, saved);
        return _store.restore(
          book,
          text.id,
          manifest: _manifest(counts),
          loadChapter: firstBlocks == null
              ? null
              : (i) async => TextChapter(
                  id: 'c$i',
                  title: 'C$i',
                  blocks: [
                    ParagraphBlock([TextRun(firstBlocks[i] ?? '')]),
                  ],
                ),
        );
      }

      test('a valid place is kept', () async {
        expect(await restored(_here, List.filled(8, 100)), _here);
      });

      test('a removed chapter goes to the last block of the last', () async {
        expect(
          await restored(_here, [4, 10]),
          const TextLocation(chapterIndex: 1, blockIndex: 9),
        );
      });

      test('a block past the end goes to the last block', () async {
        expect(
          await restored(_here, [1, 1, 1, 1, 1, 7]),
          const TextLocation(chapterIndex: 5, blockIndex: 6),
        );
      });

      test('an offset past the block length goes to its end', () async {
        expect(
          await restored(
            const TextLocation(chapterIndex: 0, charOffset: 50),
            [3],
            firstBlocks: {0: 'short'},
          ),
          const TextLocation(chapterIndex: 0, charOffset: 5),
        );
      });

      test('a text with no chapters gives the start', () async {
        expect(await restored(_here, []), TextLocation.start);
      });
    });
  });

  group('saver', () {
    late _CountingStore store;
    late String book;
    late CompanionTextLink text;
    late ReadingPositionSaver saver;

    setUp(() async {
      store = _CountingStore(_w.db, _clock);
      book = await _w.addBook('Dracula');
      text = await _link(book);
      saver = ReadingPositionSaver(
        store: store,
        clock: _clock,
        bookId: book,
        textId: text.id,
      );
    });

    const a = TextLocation(chapterIndex: 1);
    const b = TextLocation(chapterIndex: 2);

    test('saves once, 2 s after the last update', () async {
      saver.update(a);
      _clock.advance(const Duration(seconds: 1));
      saver.update(b);
      _clock.advance(const Duration(milliseconds: 1999));
      await pumpEventQueue();
      expect(store.writes, isEmpty);

      _clock.advance(const Duration(milliseconds: 1));
      await pumpEventQueue();

      expect(store.writes, [b]);
      expect(await _store.read(book, text.id), b);
    });

    for (final trigger in ReadingSaveTrigger.values) {
      test('${trigger.name} saves at once', () async {
        saver.update(a);
        await saver.flush(trigger);
        expect(store.writes, [a]);
        expect(_clock.pendingTimers, 0);
      });
    }

    test('nothing is written when nothing changed', () async {
      saver.update(a);
      await saver.flush(ReadingSaveTrigger.scrollEnd);
      saver.update(a);
      await saver.flush(ReadingSaveTrigger.tabLeave);
      _clock.advance(const Duration(minutes: 1));
      await pumpEventQueue();
      expect(store.writes, [a]);
    });

    test('a saver given the stored place does not write it again', () async {
      final again = ReadingPositionSaver(
        store: store,
        clock: _clock,
        bookId: book,
        textId: text.id,
        saved: a,
      );
      again.update(a);
      await again.flush(ReadingSaveTrigger.close);
      expect(store.writes, isEmpty);
    });

    test('a flush during a write coalesces; one write at a time', () async {
      store.gate = Completer<void>();
      saver.update(a);
      final first = saver.flush(ReadingSaveTrigger.scrollEnd);
      await pumpEventQueue();
      saver.update(b);
      final second = saver.flush(ReadingSaveTrigger.tabLeave);
      final third = saver.flush(ReadingSaveTrigger.background);
      store.gate!.complete();
      await Future.wait([first, second, third]);

      expect(store.writes, [a, b]);
      expect(store.maxInFlight, 1);
    });

    test('dispose flushes, then ignores late updates', () async {
      saver.update(a);
      await saver.dispose();
      saver.update(b);
      await saver.flush(ReadingSaveTrigger.close);
      _clock.advance(const Duration(minutes: 1));
      await pumpEventQueue();

      expect(store.writes, [a]);
      expect(_clock.pendingTimers, 0);
      await saver.dispose(); // idempotent
    });

    test(
      'a failing write is retried by the next event, never thrown',
      () async {
        store.failing = true;
        saver.update(a);
        await saver.flush(ReadingSaveTrigger.scrollEnd); // does not throw
        expect(await _store.read(book, text.id), isNull);

        store.failing = false;
        await saver.flush(ReadingSaveTrigger.tabLeave);

        expect(await _store.read(book, text.id), a);
      },
    );

    test('a debounce save that fails does not throw into the zone', () async {
      store.failing = true;
      saver.update(a);
      _clock.advance(const Duration(seconds: 2));
      await pumpEventQueue();
      store.failing = false;
      await saver.flush(ReadingSaveTrigger.close);
      expect(await _store.read(book, text.id), a);
    });

    test('a saver of a replaced text writes nothing', () async {
      await _link(book, replace: true, title: 'Another');
      saver.update(a);
      await saver.flush(ReadingSaveTrigger.close);
      expect((await _w.bookData(book)).positions, 0);
    });
  });

  group('link lifecycle', () {
    late String book;
    late CompanionTextLink text;
    setUp(() async {
      book = await _w.addBook('Dracula', chapters: 2);
      text = await _link(book);
      await _store.write(book, text.id, _here);
    });

    test('keep file then relink the same text restores it', () async {
      await _w.service.unlink(book, choice: UnlinkChoice.keepFile);
      expect(await _store.read(book, text.id), isNull, reason: 'unlinked');
      expect((await _w.bookData(book)).positions, 1);

      await _w.service.linkUnlinkedText(text.id, bookId: book);

      expect(await _store.read(book, text.id), _here);
    });

    test(
      'keep file then link it to another book starts at the start',
      () async {
        await _w.service.unlink(book, choice: UnlinkChoice.keepFile);
        final other = await _w.addBook('Carmilla', chapters: 2);
        await _w.service.linkUnlinkedText(text.id, bookId: other);

        expect(
          await _store.restore(other, text.id, manifest: _manifest([5])),
          TextLocation.start,
        );
      },
    );

    test('replacing with a different text clears it', () async {
      final second = await _link(book, replace: true, title: 'Another');

      expect(await _store.read(book, second.id), isNull);
      expect((await _w.bookData(book)).positions, 0);
    });

    test('delete file clears it', () async {
      await _store.setSavedWhileFree(book, free: true);
      await _w.service.unlink(book, choice: UnlinkChoice.deleteFile);
      expect((await _w.bookData(book)).positions, 0);
      expect(await _store.savedWhileFree(book), isFalse);
    });

    test('keep file then delete the file clears it', () async {
      await _w.service.unlink(book, choice: UnlinkChoice.keepFile);
      await _w.service.deleteUnlinkedText(text.id);
      expect((await _w.bookData(book)).positions, 0);
    });
  });
}
