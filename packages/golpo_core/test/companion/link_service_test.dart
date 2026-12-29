// Tests of CompanionTextService (add-companion-texts task 1.8): first link,
// replace, failed replace, unlink with keep or delete, the unlinked texts
// query, a failing commit and the start-up cleanup.
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/companion_link_world.dart';
import '../support/drm_fixtures.dart';

late CompanionLinkWorld _w;

CompanionTextService get _service => _w.service;

Future<CompanionLinked> _link(
  String bookId, {
  String name = 'sample-book.epub',
  List<int>? bytes,
  bool replace = false,
}) async {
  final source = await _w.pick(name, bytes ?? _w.fixture('sample-book.epub'));
  final outcome = await _service
      .link(source, bookId: bookId, replace: replace)
      .outcome;
  expect(outcome, isA<CompanionLinked>(), reason: '$outcome');
  return outcome as CompanionLinked;
}

void main() {
  setUp(() => _w = CompanionLinkWorld.create());
  tearDown(() => _w.dispose());

  group('first link', () {
    test(
      'stores the files and one row, and leaves the audiobook alone',
      () async {
        final book = await _w.addBook(
          'Dracula',
          author: 'Bram Stoker',
          coverPath: 'Covers/d.jpg',
          chapters: 12,
          positionSeconds: 1200,
        );
        final before = await _w.audiobookFacts(book);

        final linked = await _link(book);

        expect(linked.replaced, isNull);
        expect(linked.link.bookId, book);
        expect(linked.link.format, TextFormat.epub);
        expect(linked.link.sourceKind, TextSourceKind.device);
        expect(linked.link.title, 'The Sample');
        expect(await _service.linkOf(book), linked.link);
        expect(await _w.allTextRows(), hasLength(1));
        expect(_w.filesBelow('${_w.textsDirectory}/${linked.link.id}'), [
          'chapters/0.json',
          'chapters/1.json',
          'original.epub',
        ]);
        expect(_w.stagingEmpty, isTrue);
        expect(await _w.audiobookFacts(book), before);
        expect(await _w.positionSeconds(book), 1200);
        expect(_w.hookCalls.map((c) => (c.$1, c.$2.id)), [
          (book, linked.link.id),
        ]);
      },
    );

    test(
      'linkedTexts lists every linked text by book id, no unlinked',
      () async {
        final a = await _w.addBook('Dracula');
        final b = await _w.addBook('Dune');
        await _w.addBook('Emma');
        final first = await _link(a);
        await _link(b);
        await _service.unlink(b, choice: UnlinkChoice.keepFile);
        final linked = await _service.linkedTexts();
        expect(linked.keys, [a]);
        expect(linked[a], first.link);
      },
    );

    test('is sniffed by content, not by the file name', () async {
      final book = await _w.addBook('Dracula');
      final linked = await _link(book, name: 'book.txt');
      expect(linked.link.format, TextFormat.epub);
    });

    test('a second link without confirmation starts nothing', () async {
      final book = await _w.addBook('Dracula');
      final first = await _link(book);
      final source = await _w.pick(
        'other.epub',
        _w.fixture('sample-book.epub'),
      );

      final outcome = await _service.link(source, bookId: book).outcome;

      expect(outcome, isA<CompanionLinkNeedsConfirmation>());
      expect(
        (outcome as CompanionLinkNeedsConfirmation).existing.id,
        first.link.id,
      );
      expect(_w.worker.prepares, 1);
      expect(_w.textDirectories(), [first.link.id]);
    });

    test('a book that does not exist stores nothing', () async {
      final source = await _w.pick('b.epub', _w.fixture('sample-book.epub'));
      final outcome = await _service.link(source, bookId: 'nope').outcome;
      expect(outcome, isA<CompanionLinkBookMissing>());
      expect(_w.worker.prepares, 0);
      expect(_w.textDirectories(), isEmpty);
    });

    test('a rejected file leaves nothing and no link', () async {
      final book = await _w.addBook('Dracula');
      final source = await _w.pick('x.epub', epubWithEncryptionXml(adeptXml()));
      final outcome = await _service.link(source, bookId: book).outcome;
      expect(outcome, isA<CompanionLinkNotStored>());
      final ingest = (outcome as CompanionLinkNotStored).ingest;
      expect(ingest, isA<TextIngestRefused>());
      expect((ingest as TextIngestRefused).reason, TextRefusal.drmProtected);
      expect(await _service.linkOf(book), isNull);
      expect(_w.textDirectories(), isEmpty);
      expect(_w.stagingEmpty, isTrue);
    }, tags: 'security');

    test('reports progress ending with the outcome', () async {
      final book = await _w.addBook('Dracula');
      final source = await _w.pick('b.epub', _w.fixture('sample-book.epub'));
      final task = _service.link(source, bookId: book);
      final events = <TextIngestEvent>[];
      task.events.listen(events.add);
      await task.outcome;
      await Future<void>.delayed(Duration.zero);
      expect(events.last, isA<TextIngestFinished>());
      expect(events.whereType<TextIngestProgressed>(), isNotEmpty);
    });
  });

  group('commit', () {
    test(
      'a book deleted before the commit leaves no files and no rows',
      () async {
        final book = await _w.addBook('Dracula');
        _w.worker.afterPrepare = () async {
          await _w.db.customStatement('DELETE FROM items WHERE id = ?', [book]);
        };
        final source = await _w.pick('b.epub', _w.fixture('sample-book.epub'));

        final outcome = await _service.link(source, bookId: book).outcome;

        expect(outcome, isA<CompanionLinkBookMissing>());
        expect(await _w.allTextRows(), isEmpty);
        expect(_w.textDirectories(), isEmpty);
        expect(_w.stagingEmpty, isTrue);
      },
    );

    test('a link made meanwhile leaves no files and no second row', () async {
      final book = await _w.addBook('Dracula');
      final other = await _w.addBook('Other');
      final theirs = await _link(other);
      _w.worker.afterPrepare = () async {
        await _w.db.customStatement(
          'UPDATE companion_texts SET book_id = ? WHERE id = ?',
          [book, theirs.link.id],
        );
      };
      final source = await _w.pick('b.epub', _w.fixture('sample-book.epub'));

      final outcome = await _service.link(source, bookId: book).outcome;

      expect(outcome, isA<CompanionLinkNeedsConfirmation>());
      expect(await _w.allTextRows(), hasLength(1));
      expect(_w.textDirectories(), [theirs.link.id]);
      expect(await _service.linkOf(book), isNotNull);
      expect(_w.stagingEmpty, isTrue);
    });
  });

  group('replace', () {
    test(
      'swaps the link, keeps the old text unlinked, drops derived data',
      () async {
        final book = await _w.addBook('Dracula', chapters: 2);
        final first = await _link(book);
        await _w.seedBookData(book);
        _w.hookCalls.clear();
        _w.converter.title = 'The Second';

        final second = await _link(book, replace: true);

        expect(second.link.title, 'The Second');
        expect(second.link.id, isNot(first.link.id));
        expect(second.replaced?.id, first.link.id);
        expect((await _service.linkOf(book))!.id, second.link.id);
        final unlinked = await _service.unlinkedTexts();
        expect(unlinked.map((t) => t.id), [first.link.id]);
        expect(unlinked.single.bookId, isNull);
        expect(
          _w.filesBelow('${_w.textsDirectory}/${first.link.id}'),
          contains('original.epub'),
        );
        expect(await _w.bookData(book), (
          matches: 0,
          positions: 0,
          corrections: 0,
        ));
        expect(_w.hookCalls.map((c) => c.$2.id), [second.link.id]);
      },
    );

    test(
      'a DRM file leaves the old link, files and matches unchanged',
      () async {
        final book = await _w.addBook('Dracula', chapters: 2);
        final first = await _link(book);
        await _w.seedBookData(book);
        final files = _w.filesBelow(_w.textsDirectory);
        _w.hookCalls.clear();
        final source = await _w.pick(
          'x.epub',
          epubWithEncryptionXml(adeptXml()),
        );

        final outcome = await _service
            .link(source, bookId: book, replace: true)
            .outcome;

        expect(outcome, isA<CompanionLinkNotStored>());
        expect(await _service.linkOf(book), first.link);
        expect(_w.filesBelow(_w.textsDirectory), files);
        expect(await _w.bookData(book), (
          matches: 2,
          positions: 1,
          corrections: 1,
        ));
        expect(await _service.unlinkedTexts(), isEmpty);
        expect(_w.stagingEmpty, isTrue);
        expect(_w.hookCalls, isEmpty);
      },
      tags: 'security',
    );

    test('a book with no readable chapters leaves the old link', () async {
      final book = await _w.addBook('Dracula');
      final first = await _link(book);
      _w.converter.chapters = 0;
      final source = await _w.pick('e.epub', _w.fixture('sample-book.epub'));

      final outcome = await _service
          .link(source, bookId: book, replace: true)
          .outcome;

      final ingest = (outcome as CompanionLinkNotStored).ingest;
      expect((ingest as TextIngestRefused).reason, TextRefusal.corrupt);
      expect(ingest.message, 'This book could not be read');
      expect(await _service.linkOf(book), first.link);
      expect(_w.textDirectories(), [first.link.id]);
    });

    test('a cancel leaves the old link intact', () async {
      final book = await _w.addBook('Dracula');
      final first = await _link(book);
      final token = ImportCancelToken();
      final source = await _w.pick('b.epub', _w.fixture('sample-book.epub'));
      final task = _service.link(
        source,
        bookId: book,
        replace: true,
        cancelToken: token,
      );
      token.cancel();

      final outcome = await task.outcome;

      expect(
        (outcome as CompanionLinkNotStored).ingest,
        isA<TextIngestCancelled>(),
      );
      expect(await _service.linkOf(book), first.link);
      expect(_w.textDirectories(), [first.link.id]);
      expect(_w.stagingEmpty, isTrue);
    });

    test('a failing match hook is reported and the link stands', () async {
      final book = await _w.addBook('Dracula');
      final failing = _w.newService(
        onLinked: (_, _, _) => throw StateError('matcher broke'),
      );
      final source = await _w.pick('b.epub', _w.fixture('sample-book.epub'));
      final outcome = await failing.link(source, bookId: book).outcome;
      expect((outcome as CompanionLinked).matchHookFailed, isTrue);
      expect(await failing.linkOf(book), isNotNull);
    });
  });

  group('unlink', () {
    test('keep: the text becomes unlinked and its files stay', () async {
      final book = await _w.addBook(
        'Dracula',
        author: 'Bram Stoker',
        chapters: 12,
        positionSeconds: 1200,
      );
      final linked = await _link(book);
      await _w.seedBookData(book);
      final before = await _w.audiobookFacts(book);

      final outcome = await _service.unlink(
        book,
        choice: UnlinkChoice.keepFile,
      );

      expect(outcome, isA<CompanionUnlinked>());
      expect(await _service.linkOf(book), isNull);
      expect((await _service.unlinkedTexts()).map((t) => t.id), [
        linked.link.id,
      ]);
      expect(
        _w.filesBelow('${_w.textsDirectory}/${linked.link.id}'),
        contains('original.epub'),
      );
      // Kept for a relink of the same text (task 1.26).
      expect(await _w.bookData(book), (
        matches: 2,
        positions: 1,
        corrections: 1,
      ));
      expect(await _w.audiobookFacts(book), before);
    });

    test('delete: row, file, cache and derived data are gone', () async {
      final book = await _w.addBook('Dracula', chapters: 2);
      final linked = await _link(book);
      await _w.seedBookData(book);
      final bytes = _w.storedTextBytes();
      expect(bytes, greaterThan(0));

      final outcome = await _service.unlink(
        book,
        choice: UnlinkChoice.deleteFile,
      );

      expect((outcome as CompanionUnlinked).filesRemoved, isTrue);
      expect(await _service.linkOf(book), isNull);
      expect(await _service.textById(linked.link.id), isNull);
      expect(await _service.unlinkedTexts(), isEmpty);
      expect(_w.textDirectories(), isEmpty);
      expect(_w.storedTextBytes(), 0);
      expect(await _w.bookData(book), (
        matches: 0,
        positions: 0,
        corrections: 0,
      ));
      expect(await _w.positionSeconds(book), 0);
    });

    test('a book without a text has nothing to unlink', () async {
      final book = await _w.addBook('Dracula');
      expect(
        await _service.unlink(book, choice: UnlinkChoice.deleteFile),
        isA<CompanionNothingToUnlink>(),
      );
    });
  });

  group('unlinked texts', () {
    test('lists unlinked texts newest first, not linked ones', () async {
      var tick = 0;
      final service = _w.newService(
        clock: () => DateTime.utc(2026, 1, 1, 0, 0, tick++),
      );
      final ids = <String>[];
      for (final title in ['A', 'B', 'C']) {
        final book = await _w.addBook(title);
        final source = await _w.pick(
          '$title.epub',
          _w.fixture('sample-book.epub'),
        );
        final linked =
            (await service.link(source, bookId: book).outcome)
                as CompanionLinked;
        ids.add(linked.link.id);
        if (title != 'C') {
          await service.unlink(book, choice: UnlinkChoice.keepFile);
        }
      }

      expect((await service.unlinkedTexts()).map((t) => t.id), [
        ids[1],
        ids[0],
      ]);
    });

    test('linking one again copies nothing', () async {
      final book = await _w.addBook('Dracula');
      final other = await _w.addBook('Other');
      final first = await _link(other);
      await _service.unlink(other, choice: UnlinkChoice.keepFile);
      final prepares = _w.worker.prepares;
      final files = _w.filesBelow(_w.textsDirectory);

      final outcome = await _service.linkUnlinkedText(
        first.link.id,
        bookId: book,
      );

      expect((outcome as CompanionLinked).link.bookId, book);
      expect(outcome.link.id, first.link.id);
      expect(_w.worker.prepares, prepares);
      expect(_w.filesBelow(_w.textsDirectory), files);
      expect(await _service.unlinkedTexts(), isEmpty);
      expect(_w.hookCalls.last.$2.id, first.link.id);
    });

    test(
      'deleting one removes its row and files, never a linked text',
      () async {
        final book = await _w.addBook('Dracula');
        final other = await _w.addBook('Other');
        final linked = await _link(book);
        final spare = await _link(other);
        await _service.unlink(other, choice: UnlinkChoice.keepFile);

        expect(await _service.deleteUnlinkedText(linked.link.id), isFalse);
        expect(await _service.deleteUnlinkedText('nope'), isFalse);
        expect(await _service.deleteUnlinkedText(spare.link.id), isTrue);

        expect(await _service.unlinkedTexts(), isEmpty);
        expect(_w.textDirectories(), [linked.link.id]);
        expect(await _service.linkOf(book), linked.link);
      },
    );

    test('a linked, missing or file-less text cannot be linked', () async {
      final book = await _w.addBook('Dracula');
      final other = await _w.addBook('Other');
      final linked = await _link(other);
      expect(
        await _service.linkUnlinkedText(linked.link.id, bookId: book),
        isA<CompanionLinkTextUnavailable>(),
      );
      expect(
        await _service.linkUnlinkedText('nope', bookId: book),
        isA<CompanionLinkTextUnavailable>(),
      );
      await _service.unlink(other, choice: UnlinkChoice.keepFile);
      Directory('${_w.textsDirectory}/${linked.link.id}')
          .deleteSync(recursive: true);
      expect(
        await _service.linkUnlinkedText(linked.link.id, bookId: book),
        isA<CompanionLinkTextUnavailable>(),
      );
      expect(await _service.linkOf(book), isNull);
    });

    test('replacing with an unlinked text swaps the two', () async {
      final book = await _w.addBook('Dracula');
      final other = await _w.addBook('Other');
      final spare = await _link(other);
      await _service.unlink(other, choice: UnlinkChoice.keepFile);
      final current = await _link(book);

      expect(
        await _service.linkUnlinkedText(spare.link.id, bookId: book),
        isA<CompanionLinkNeedsConfirmation>(),
      );
      final outcome = await _service.linkUnlinkedText(
        spare.link.id,
        bookId: book,
        replace: true,
      ) as CompanionLinked;

      expect(outcome.replaced?.id, current.link.id);
      expect((await _service.unlinkedTexts()).map((t) => t.id), [
        current.link.id,
      ]);
    });
  });

  group('start', () {
    test(
      'removes staging and an uncommitted text directory, keeps rows',
      () async {
        final book = await _w.addBook('Dracula');
        final linked = await _link(book);
        Directory('${_w.stagingDirectory}/crashed').createSync(recursive: true);
        File('${_w.stagingDirectory}/crashed/x').writeAsStringSync('x');
        final orphan = Directory('${_w.textsDirectory}/orphan')
          ..createSync(recursive: true);
        File('${orphan.path}/original.epub').writeAsStringSync('x');
        File('${orphan.path}/${TextIngestLayout.inProgressMarker}')
            .writeAsStringSync('');
        final done = Directory('${_w.textsDirectory}/${linked.link.id}');
        File('${done.path}/${TextIngestLayout.inProgressMarker}')
            .writeAsStringSync('');

        final report = await _service.start();

        expect(report.removedStaging, hasLength(1));
        expect(report.removedTextDirectories, hasLength(1));
        expect(report.completedTexts, [linked.link.id]);
        expect(_w.textDirectories(), [linked.link.id]);
        expect(
          _w.filesBelow(done.path),
          isNot(contains(TextIngestLayout.inProgressMarker)),
        );
        expect(await _service.linkOf(book), linked.link);
        expect(_w.stagingEmpty, isTrue);
      },
    );
  });
}
