/// Behaviour every [BookSource] must show.
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

/// What a contract run needs from an implementation.
///
/// - [bookId] is titled "Dune" by "Herbert" and has two files: index 0 named
///   `z-part.mp3` with a stored duration of one hour, then index 1 named
///   `a-part.mp3` with two hours (so name order and play order differ), and
///   two chapters "One" (0 to 1 h) and "Two" (1 h to 3 h). It is followed by
///   [nextId] in its folder, with a folder in between.
/// - [nextId] is the last book of that folder.
/// - [noChaptersId] has one file and no chapters.
/// - [noFilesId] has no files.
/// - [folderBooks] are the books of another folder in its display order,
///   which is the manual order C, A, B (the library creates them as A, B, C
///   and reorders). A subfolder sits between A and B, and the parent of the
///   folder holds another book after the folder.
final class BookSourceFixture {
  /// Creates a fixture.
  const BookSourceFixture({
    required this.source,
    required this.bookId,
    required this.nextId,
    required this.noChaptersId,
    required this.noFilesId,
    required this.folderBooks,
    required this.breakSecondFile,
    required this.dispose,
  });

  /// The source under test.
  final BookSource source;

  /// The book described above.
  final String bookId;

  /// The book after [bookId]; it is last in its folder.
  final String nextId;

  /// A book with one file and no chapters.
  final String noChaptersId;

  /// A book without files.
  final String noFilesId;

  /// Books C, A and B, in display order.
  final List<String> folderBooks;

  /// Makes file 1 of [bookId] missing.
  final void Function() breakSecondFile;

  /// Releases resources.
  final Future<void> Function() dispose;
}

Matcher _fails(BookSourceFailure failure) => throwsA(
  isA<BookSourceException>().having((e) => e.failure, 'failure', failure),
);

/// Registers the contract tests; [create] makes a fresh fixture per test.
void bookSourceContract(
  String name,
  Future<BookSourceFixture> Function() create,
) {
  group('BookSource contract: $name', () {
    late BookSourceFixture f;
    setUp(() async => f = await create());
    tearDown(() => f.dispose());

    group('files and chapters', () {
      test('open returns files, chapters and title metadata', () async {
        final book = await f.source.open(f.bookId);
        expect(book.id, f.bookId);
        expect(book.title, 'Dune');
        expect(book.author, 'Herbert');
        expect(book.files.map((x) => x.index), [0, 1]);
        expect(book.files.map((x) => x.duration), [
          const Duration(hours: 1),
          const Duration(hours: 2),
        ]);
        for (final file in book.files) {
          expect(file.location, startsWith('/'));
        }
        expect(book.chapters.map((c) => c.title), ['One', 'Two']);
        expect(book.chapters[1].start, const Duration(hours: 1));
        expect(book.chapters[1].end, const Duration(hours: 3));
      });

      test('files come in play order, not name order', () async {
        final book = await f.source.open(f.bookId);
        expect(book.files.map((x) => fileDisplayName(x.location)), [
          'z-part.mp3',
          'a-part.mp3',
        ]);
      });

      test('chapters come in order and tile the book', () async {
        final book = await f.source.open(f.bookId);
        expect(book.chapters.map((c) => c.index), [0, 1]);
        expect(book.chapters.first.start, Duration.zero);
        expect(book.chapters.first.end, book.chapters[1].start);
      });

      test('a book without chapter metadata has no chapters', () async {
        final book = await f.source.open(f.noChaptersId);
        expect(book.files, hasLength(1));
        expect(book.chapters, isEmpty);
      });

      test('opening the same book twice gives equal books', () async {
        expect(await f.source.open(f.bookId), await f.source.open(f.bookId));
      });
    });

    group('failures', () {
      test('an unknown book fails with unknownBook', () async {
        await expectLater(
          f.source.open('nope'),
          _fails(BookSourceFailure.unknownBook),
        );
      });

      test('a book without files fails with noFiles', () async {
        await expectLater(
          f.source.open(f.noFilesId),
          _fails(BookSourceFailure.noFiles),
        );
      });

      test('a missing file fails with missingFiles and its index', () async {
        f.breakSecondFile();
        await expectLater(
          f.source.open(f.bookId),
          throwsA(
            isA<BookSourceException>()
                .having(
                  (e) => e.failure,
                  'failure',
                  BookSourceFailure.missingFiles,
                )
                .having((e) => e.bookId, 'bookId', f.bookId)
                .having((e) => e.missingIndexes, 'missingIndexes', [1])
                .having((e) => e.missingNames, 'missingNames', ['a-part.mp3']),
          ),
        );
      });
    });

    test('watchAvailableFiles starts with the complete files', () async {
      expect(await f.source.watchAvailableFiles(f.bookId).first, {0, 1});
      expect(await f.source.watchAvailableFiles(f.noChaptersId).first, {0});
      expect(await f.source.watchAvailableFiles('nope').first, isEmpty);
    });

    test('watchAvailableFiles of a complete book reports no error', () async {
      final errors = <Object>[];
      final seen = <Set<int>>[];
      final sub = f.source
          .watchAvailableFiles(f.bookId)
          .listen(seen.add, onError: errors.add);
      await pumpEventQueue();
      await sub.cancel();
      expect(seen.first, {0, 1});
      expect(errors, isEmpty);
    });

    group('folder display order', () {
      test('nextBookId follows display order and ends with null', () async {
        expect(await f.source.nextBookId(f.bookId), f.nextId);
        expect(await f.source.nextBookId(f.nextId), isNull);
        expect(await f.source.nextBookId('nope'), isNull);
      });

      test('the manual order C, A, B is followed', () async {
        final [c, a, b] = f.folderBooks;
        expect(await f.source.nextBookId(c), a);
        expect(await f.source.nextBookId(a), b);
      });

      test('the last book of a folder does not continue outside it', () async {
        expect(await f.source.nextBookId(f.folderBooks.last), isNull);
      });
    });
  });
}
