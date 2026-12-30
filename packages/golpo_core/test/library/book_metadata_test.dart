// The details of a book, where each came from and who may replace whom
// (complete-book-details task 2.2, design D1).
@Timeout(Duration(seconds: 30))
library;

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/book_metadata_support.dart';

const _plugin = DetailSource.plugin('org.example.meta');
const _other = DetailSource.plugin('org.example.other');
const _file = DetailSource.file();

const _all = BookDetailValues(
  narrators: ['Ann Reader', 'Bo Voice'],
  series: BookSeries('Saga', '0.5'),
  description: 'First line.\nSecond line.',
  publisher: 'House',
  releaseDate: '1999',
  language: 'en-gb',
  isbn: '978-0-306-40615-7',
);

Matcher _refused(LibraryErrorKind kind) =>
    throwsA(isA<LibraryException>().having((e) => e.kind, 'kind', kind));

void main() {
  late LibraryDatabase db;
  late DriftLibraryRepository repo;
  late String id;

  setUp(() async {
    db = LibraryDatabase(NativeDatabase.memory());
    repo = DriftLibraryRepository(db);
    id = (await repo.createBook(const NewBook(title: 'Tape'))).id;
  });
  tearDown(() => db.close());

  Future<Map<String, String>> details() async =>
      describeMetadata(await repo.getMetadata(id));

  group('filling', () {
    test('a candidate fills every missing field with its source', () async {
      expect(await details(), isEmpty);
      final filled = await repo.fillMissingDetails(
        id,
        author: 'Writer',
        coverPath: 'Covers/x.jpg',
        details: _all,
        source: _plugin,
      );
      expect(filled, MissingDetail.values.toSet());
      expect(await details(), {
        'author': 'Writer @ plugin(org.example.meta)',
        'cover': 'Covers/x.jpg @ plugin(org.example.meta)',
        'narrators': '[Ann Reader, Bo Voice] @ plugin(org.example.meta)',
        'series': 'BookSeries(Saga, 0.5) @ plugin(org.example.meta)',
        'description': 'First line.\nSecond line. @ plugin(org.example.meta)',
        'publisher': 'House @ plugin(org.example.meta)',
        'releaseDate': '1999 @ plugin(org.example.meta)',
        'language': 'en-GB @ plugin(org.example.meta)',
        'isbn': '9780306406157 @ plugin(org.example.meta)',
      });
    });

    test(
      'a chosen match replaces a plugin, not the user or the file',
      () async {
        await repo.fillMissingDetails(id, details: _all, source: _other);
        await repo.updateBookDetails(id, language: const FieldChange('bn'));
        await repo.fillMissingDetails(
          id,
          details: const BookDetailValues(publisher: 'From tags'),
          source: _file,
        );
        await repo.fillMissingDetails(
          id,
          details: const BookDetailValues(
            narrators: ['New'],
            publisher: 'New',
            language: 'fr',
          ),
          source: _plugin,
          replacingPlugins: {
            MissingDetail.narrators,
            MissingDetail.publisher,
            MissingDetail.releaseDate,
            MissingDetail.language,
          },
        );
        final now = await details();
        expect(now['narrators'], '[New] @ plugin(org.example.meta)');
        expect(now['publisher'], 'From tags @ file');
        expect(now['language'], 'bn @ user');
        // Given up although the choice says nothing about it.
        expect(now, isNot(contains('releaseDate')));
        expect(
          now['series'],
          'BookSeries(Saga, 0.5) @ plugin(org.example.other)',
        );
      },
    );

    test('a plugin fills only gaps', () async {
      await repo.updateBookDetails(id, narrators: const FieldChange(['Me']));
      await repo.fillMissingDetails(
        id,
        details: const BookDetailValues(publisher: 'From tags'),
        source: _file,
      );
      await repo.fillMissingDetails(
        id,
        details: const BookDetailValues(language: 'bn'),
        source: _other,
      );
      final filled = await repo.fillMissingDetails(
        id,
        details: _all,
        source: _plugin,
      );
      expect(filled, {
        MissingDetail.series,
        MissingDetail.description,
        MissingDetail.releaseDate,
        MissingDetail.isbn,
      });
      final now = await details();
      expect(now['narrators'], '[Me] @ user');
      expect(now['publisher'], 'From tags @ file');
      expect(now['language'], 'bn @ plugin(org.example.other)');
    });

    test('the file takes the place of a plugin, not of the user or of '
        'itself', () async {
      await repo.updateBookDetails(id, publisher: const FieldChange('Mine'));
      await repo.fillMissingDetails(
        id,
        author: 'Plugin author',
        details: const BookDetailValues(narrators: ['P'], publisher: 'P'),
        source: _plugin,
      );
      expect(
        await repo.fillMissingDetails(
          id,
          author: 'File author',
          details: const BookDetailValues(narrators: ['F'], publisher: 'F'),
          source: _file,
        ),
        {MissingDetail.narrators},
      );
      expect(
        await repo.fillMissingDetails(
          id,
          details: const BookDetailValues(narrators: ['F2']),
          source: _file,
        ),
        isEmpty,
      );
      expect(await details(), {
        'author': 'Plugin author @ plugin(org.example.meta)',
        'narrators': '[F] @ file',
        'publisher': 'Mine @ user',
      });
    });

    test('a cleared field is never filled and is not the same as an unknown '
        'one', () async {
      await repo.updateBookDetails(
        id,
        narrators: const FieldChange([]),
        series: const FieldChange(null),
        description: const FieldChange('  '),
        publisher: const FieldChange(null),
        releaseDate: const FieldChange(null),
        language: const FieldChange(null),
        isbn: const FieldChange(null),
      );
      for (final source in const [_plugin, _file]) {
        expect(
          await repo.fillMissingDetails(id, details: _all, source: source),
          isEmpty,
        );
      }
      final m = (await repo.getMetadata(id))!;
      expect(m.description.isCleared, isTrue);
      expect(m.author.isCleared, isFalse);
      expect(await repo.editedByUser(id), {
        for (final d in MissingDetail.values)
          if (d != MissingDetail.author && d != MissingDetail.cover) d,
      });
    });

    test(
      'an author or cover filled without a source has an unknown one',
      () async {
        await repo.fillMissingDetails(
          id,
          author: 'A',
          coverPath: 'Covers/x.jpg',
        );
        final m = (await repo.getMetadata(id))!;
        expect((m.author.value, m.author.source), ('A', null));
        expect((m.cover.value, m.cover.source), ('Covers/x.jpg', null));
      },
    );

    test(
      'values that are not valid are left out, a long description is cut',
      () async {
        final long = 'ক' * (BookDetailLimits.maxDescriptionLength + 5);
        final filled = await repo.fillMissingDetails(
          id,
          details: BookDetailValues(
            narrators: ['  ', 'A\u202Eb', 'n' * 201, 'Ab', 'Ab'],
            series: BookSeries('S', '9' * 33),
            description: long,
            publisher: 'p' * 201,
            releaseDate: '1999-02-30',
            language: 'English',
            isbn: '9780306406158',
          ),
          source: _plugin,
        );
        expect(filled, {
          MissingDetail.narrators,
          MissingDetail.series,
          MissingDetail.description,
        });
        final m = (await repo.getMetadata(id))!;
        expect(m.narrators.value, ['Ab']);
        expect(m.series.value, const BookSeries('S'));
        expect(
          m.description.value!.length,
          BookDetailLimits.maxDescriptionLength,
        );
      },
    );

    test('an unknown book and a folder get nothing', () async {
      final folder = await repo.createFolder(title: 'F');
      for (final other in ['nobody', folder.id]) {
        expect(
          await repo.fillMissingDetails(
            other,
            author: 'A',
            details: _all,
            source: _plugin,
          ),
          isEmpty,
        );
        expect(await repo.getMetadata(other), isNull);
      }
    });

    test('details need a source, and the user is not one', () {
      expect(
        () => repo.fillMissingDetails(id, details: _all),
        throwsArgumentError,
      );
      expect(
        () => repo.fillMissingDetails(
          id,
          details: _all,
          source: const DetailSource.user(),
        ),
        throwsArgumentError,
      );
    });
  });

  group('the edit of the user', () {
    test('replaces any value and changes only what is given', () async {
      await repo.fillMissingDetails(
        id,
        author: 'P',
        details: _all,
        source: _plugin,
      );
      await repo.updateBookDetails(
        id,
        author: const FieldChange('Me'),
        series: const FieldChange(BookSeries('Saga', '1-3')),
        releaseDate: const FieldChange('2001-05'),
      );
      final now = await details();
      expect(now['author'], 'Me @ user');
      expect(now['series'], 'BookSeries(Saga, 1-3) @ user');
      expect(now['releaseDate'], '2001-05 @ user');
      expect(now['publisher'], 'House @ plugin(org.example.meta)');
    });

    test(
      'is refused as a whole when a value is too long or not valid',
      () async {
        final long = 'x' * (BookDetailLimits.maxDescriptionLength + 1);
        for (final (kind, edit)
            in <(LibraryErrorKind, Future<void> Function())>[
              (
                LibraryErrorKind.nameTooLong,
                () => repo.updateBookDetails(
                  id,
                  title: 'New',
                  publisher: const FieldChange('House'),
                  description: FieldChange(long),
                ),
              ),
              (
                LibraryErrorKind.nameTooLong,
                () => repo.updateBookDetails(
                  id,
                  narrators: FieldChange([for (var i = 0; i < 21; i++) 'N$i']),
                ),
              ),
              (
                LibraryErrorKind.invalidDetail,
                () => repo.updateBookDetails(
                  id,
                  title: 'New',
                  isbn: const FieldChange('123'),
                ),
              ),
            ]) {
          await expectLater(edit(), _refused(kind));
        }
        expect(await details(), isEmpty);
        expect((await repo.getItem(id))!.title, 'Tape');
      },
    );
  });

  group('removing the values of a plugin', () {
    test(
      'takes only that plugin, and the fields can be filled again',
      () async {
        final second = (await repo.createBook(const NewBook(title: 'B'))).id;
        await repo.fillMissingDetails(
          id,
          author: 'P',
          coverPath: 'Covers/p.jpg',
          details: const BookDetailValues(narrators: ['P'], publisher: 'P'),
          source: _plugin,
        );
        await repo.updateBookDetails(id, publisher: const FieldChange('Mine'));
        await repo.fillMissingDetails(
          id,
          details: const BookDetailValues(language: 'en'),
          source: _other,
        );
        await repo.fillMissingDetails(
          second,
          details: const BookDetailValues(isbn: '0306406152'),
          source: _plugin,
        );

        expect(await repo.removePluginDetails('org.example.meta'), [
          'Covers/p.jpg',
        ]);

        expect(await details(), {
          'publisher': 'Mine @ user',
          'language': 'en @ plugin(org.example.other)',
        });
        expect(describeMetadata(await repo.getMetadata(second)), isEmpty);
        expect(await repo.fillMissingDetails(id, author: 'Q', source: _other), {
          MissingDetail.author,
        });
        expect(await repo.searchLibrary('q'), hasLength(1));
      },
    );

    test('keeps an author and a cover the user changed since, and a cover '
        'another book uses', () async {
      final second = await repo.createBook(
        const NewBook(title: 'B', coverPath: 'Covers/p.jpg'),
      );
      await repo.fillMissingDetails(
        id,
        author: 'P',
        coverPath: 'Covers/p.jpg',
        source: _plugin,
      );
      await repo.updateBookDetails(id, author: const FieldChange('Me'));
      expect(await repo.removePluginDetails('org.example.meta'), isEmpty);
      expect(await details(), {'author': 'Me @ user'});
      final other = (await repo.getItem(second.id))! as LibraryBook;
      expect(other.coverPath, 'Covers/p.jpg');
    });
  });

  test('deleting the book deletes its details', () async {
    await repo.fillMissingDetails(id, details: _all, source: _plugin);
    await repo.delete(id);
    expect(await db.select(db.bookDetailRows).get(), isEmpty);
  });

  test('a failed write does not carry the description', () async {
    await db.customStatement(
      'CREATE TRIGGER full BEFORE INSERT ON book_details '
      "BEGIN SELECT RAISE(ABORT, 'no room'); END",
    );
    await expectLater(
      repo.fillMissingDetails(
        id,
        details: const BookDetailValues(description: 'zzsecret text'),
        source: _plugin,
      ),
      throwsA(
        isA<LibraryException>()
            .having((e) => e.kind, 'kind', LibraryErrorKind.writeFailed)
            .having((e) => '$e', 'text', isNot(contains('zzsecret'))),
      ),
    );
  });

  test('ISBNs are checked and stored without separators', () {
    expect(normalizeIsbn('ISBN 0-306-40615-2'), '0306406152');
    expect(normalizeIsbn('isbn-13: 978 0 306 40615 7'), '9780306406157');
    expect(normalizeIsbn('urn:isbn:080442957x'), '080442957X');
    expect(normalizeIsbn('0-306-40615-3'), isNull);
    expect(normalizeIsbn('B00ABCDEFG'), isNull);
    expect(normalizeIsbn(''), isNull);
  });
}
