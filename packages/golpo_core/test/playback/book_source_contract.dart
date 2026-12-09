/// Behaviour every [BookSource] must show.
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

/// What a contract run needs from an implementation. The book [bookId] is
/// titled "Dune" by "Herbert", has two files (indexes 0 and 1, with stored
/// durations of one and two hours) and two chapters, and is followed by
/// [nextId] in its folder (with a folder in between in the real library).
final class BookSourceFixture {
  /// Creates a fixture.
  const BookSourceFixture({
    required this.source,
    required this.bookId,
    required this.nextId,
    required this.breakSecondFile,
    required this.dispose,
  });

  /// The source under test.
  final BookSource source;

  /// The book described above.
  final String bookId;

  /// The book after [bookId]; it is last in its folder.
  final String nextId;

  /// Makes file 1 of [bookId] missing.
  final void Function() breakSecondFile;

  /// Releases resources.
  final Future<void> Function() dispose;
}

/// Registers the contract tests; [create] makes a fresh fixture per test.
void bookSourceContract(
  String name,
  Future<BookSourceFixture> Function() create,
) {
  group('BookSource contract: $name', () {
    late BookSourceFixture f;
    setUp(() async => f = await create());
    tearDown(() => f.dispose());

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

    test('an unknown book fails with unknownBook', () async {
      await expectLater(
        f.source.open('nope'),
        throwsA(
          isA<BookSourceException>().having(
            (e) => e.failure,
            'failure',
            BookSourceFailure.unknownBook,
          ),
        ),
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
              .having((e) => e.missingIndexes, 'missingIndexes', [1])
              .having((e) => e.missingNames, 'missingNames', hasLength(1)),
        ),
      );
    });

    test('watchAvailableFiles starts with the complete files', () async {
      expect(await f.source.watchAvailableFiles(f.bookId).first, {0, 1});
      expect(await f.source.watchAvailableFiles('nope').first, isEmpty);
    });

    test('nextBookId follows display order and ends with null', () async {
      expect(await f.source.nextBookId(f.bookId), f.nextId);
      expect(await f.source.nextBookId(f.nextId), isNull);
      expect(await f.source.nextBookId('nope'), isNull);
    });
  });
}
