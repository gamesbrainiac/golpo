/// Behaviour every [BookmarkStore] must show.
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

/// What a contract run needs from an implementation.
final class BookmarkStoreFixture {
  const BookmarkStoreFixture({
    required this.store,
    required this.bookId,
    required this.otherBookId,
    required this.removeBook,
    required this.reopen,
    required this.dispose,
  });

  /// The store under test.
  final BookmarkStore store;

  /// An existing book.
  final String bookId;

  /// A second existing book.
  final String otherBookId;

  /// Deletes a book the way the library does (bookmarks go with it).
  final Future<void> Function(String bookId) removeBook;

  /// A store over what [store] made durable, as a restarted process reads it.
  final Future<BookmarkStore> Function() reopen;

  /// Releases resources.
  final Future<void> Function() dispose;
}

final _t0 = DateTime.utc(2026, 12, 10, 8);

Future<void> _failsWith(Future<Object?> action, BookmarkFailure failure) =>
    expectLater(
      action,
      throwsA(
        isA<BookmarkException>().having((e) => e.failure, 'failure', failure),
      ),
    );

/// Registers the contract tests; [create] makes a fresh fixture per test.
void bookmarkStoreContract(
  String name,
  Future<BookmarkStoreFixture> Function() create,
) {
  group('BookmarkStore contract: $name', () {
    late BookmarkStoreFixture f;
    setUp(() async => f = await create());
    tearDown(() => f.dispose());

    Future<Bookmark> put(
      int positionMs, {
      BookmarkKind kind = BookmarkKind.manual,
      String? note,
      DateTime? at,
      String? book,
    }) => f.store.insert(
      bookId: book ?? f.bookId,
      positionMs: positionMs,
      createdAt: at ?? _t0,
      kind: kind,
      note: note,
    );

    test('insert returns what get reads back', () async {
      final b = await put(3730000, note: 'Great quote');
      expect(b.bookId, f.bookId);
      expect(b.positionMs, 3730000);
      expect(b.note, 'Great quote');
      expect(b.kind, BookmarkKind.manual);
      expect(b.createdAt.millisecondsSinceEpoch, _t0.millisecondsSinceEpoch);
      expect(await f.store.get(b.id), b);
      expect(await f.store.get(b.id + 100), isNull);
    });

    test('ids are never reused after a delete', () async {
      final a = await put(1000);
      expect(await f.store.delete(a.id), isTrue);
      final b = await put(1000);
      expect(b.id, isNot(a.id));
    });

    test('an unknown book is rejected without a raw error', () async {
      await _failsWith(put(1000, book: 'nope'), BookmarkFailure.unknownBook);
      expect(await f.store.list('nope'), isEmpty);
    });

    test('lists one book by position then id', () async {
      final late1 = await put(9000);
      final early = await put(1000);
      final late2 = await put(9000, kind: BookmarkKind.automatic);
      await put(5000, book: f.otherBookId);
      expect(await f.store.list(f.bookId), [early, late1, late2]);
      expect(await f.store.list(f.otherBookId), hasLength(1));
    });

    test(
      'inRange is inclusive at the start and exclusive at the end',
      () async {
        final a = await put(1000);
        final b = await put(1999);
        await put(2000);
        await put(999);
        expect(await f.store.inRange(f.bookId, 1000, 2000), [a, b]);
        expect(await f.store.inRange(f.otherBookId, 0, 99999), isEmpty);
      },
    );

    test('count by kind', () async {
      await put(1);
      await put(2);
      await put(3, kind: BookmarkKind.automatic);
      await put(4, book: f.otherBookId);
      expect(await f.store.count(f.bookId), 3);
      expect(await f.store.count(f.bookId, kind: BookmarkKind.manual), 2);
      expect(await f.store.count(f.bookId, kind: BookmarkKind.automatic), 1);
      expect(await f.store.count('nope'), 0);
    });

    test('update changes note and kind only', () async {
      final a = await put(1000, kind: BookmarkKind.automatic);
      final u = await f.store.update(
        a.id,
        note: 'Revisit',
        kind: BookmarkKind.manual,
      );
      expect(u!.note, 'Revisit');
      expect(u.kind, BookmarkKind.manual);
      expect(u.positionMs, 1000);
      expect(u.createdAt, a.createdAt);
      expect(await f.store.get(a.id), u);
      final cleared = await f.store.update(
        a.id,
        note: null,
        kind: BookmarkKind.manual,
      );
      expect(cleared!.note, isNull);
      expect(
        await f.store.update(999, note: 'x', kind: BookmarkKind.manual),
        isNull,
      );
    });

    test('delete says whether anything was deleted', () async {
      final a = await put(1000);
      expect(await f.store.delete(a.id), isTrue);
      expect(await f.store.delete(a.id), isFalse);
      expect(await f.store.get(a.id), isNull);
    });

    test('restore puts a deleted bookmark back unchanged', () async {
      final a = await put(
        1000,
        note: 'keep',
        at: _t0.add(const Duration(minutes: 3)),
      );
      await f.store.delete(a.id);
      await f.store.restore(a);
      expect(await f.store.get(a.id), a);
      expect(await f.store.list(f.bookId), [a]);
      await _failsWith(f.store.restore(a), BookmarkFailure.idTaken);
      final next = await put(2000);
      expect(next.id, greaterThan(a.id));
    });

    test('restore of a bookmark whose book is gone is rejected', () async {
      final a = await put(1000);
      await f.removeBook(f.bookId);
      await _failsWith(f.store.restore(a), BookmarkFailure.unknownBook);
    });

    test('oldestAutomatic orders by created time then id', () async {
      final newer = await put(
        1,
        kind: BookmarkKind.automatic,
        at: _t0.add(const Duration(minutes: 2)),
      );
      final older = await put(
        9,
        kind: BookmarkKind.automatic,
        at: _t0.add(const Duration(minutes: 1)),
      );
      final tie = await put(
        5,
        kind: BookmarkKind.automatic,
        at: _t0.add(const Duration(minutes: 1)),
      );
      await put(2, at: _t0.subtract(const Duration(days: 1)));
      await put(
        3,
        kind: BookmarkKind.automatic,
        book: f.otherBookId,
        at: _t0.subtract(const Duration(days: 1)),
      );
      expect(await f.store.oldestAutomatic(f.bookId, limit: 10), [
        older,
        tie,
        newer,
      ]);
      expect(await f.store.oldestAutomatic(f.bookId, limit: 2), [older, tie]);
    });

    test('deleting the book removes its bookmarks and only its own', () async {
      await put(1000);
      await put(2000, kind: BookmarkKind.automatic);
      final keep = await put(3000, book: f.otherBookId);
      await f.removeBook(f.bookId);
      expect(await f.store.list(f.bookId), isEmpty);
      expect(await f.store.count(f.bookId), 0);
      expect(await f.store.list(f.otherBookId), [keep]);
    });

    test('bookmarks survive a restart', () async {
      final a = await put(1000, note: 'n');
      final b = await put(2000, kind: BookmarkKind.automatic);
      final again = await f.reopen();
      expect(await again.list(f.bookId), [a, b]);
      final c = await again.insert(
        bookId: f.bookId,
        positionMs: 3000,
        createdAt: _t0,
        kind: BookmarkKind.manual,
      );
      expect(c.id, greaterThan(b.id));
    });

    test('watch emits the list, every change and a book delete', () async {
      final seen = <List<Bookmark>>[];
      final sub = f.store.watch(f.bookId).listen(seen.add);
      addTearDown(sub.cancel);
      Future<void> until(int n) async {
        while (seen.length < n) {
          await Future<void>.delayed(Duration.zero);
        }
      }

      await until(1);
      expect(seen.last, isEmpty);

      final a = await put(1000);
      await until(2);
      expect(seen.last, [a]);

      // A change in another book is not a change of this list.
      await put(5, book: f.otherBookId);
      final u = (await f.store.update(
        a.id,
        note: 'x',
        kind: BookmarkKind.manual,
      ))!;
      await until(3);
      expect(seen.last, [u]);
      expect(seen, hasLength(3));

      await f.store.delete(a.id);
      await until(4);
      expect(seen.last, isEmpty);

      await put(2000);
      await until(5);
      await f.removeBook(f.bookId);
      await until(6);
      expect(seen.last, isEmpty);
    });
  });
}
