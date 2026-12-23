import 'dart:async';

import 'package:drift/native.dart';
import 'package:golpo_bdd/performance_budget.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:test/test.dart';

import '../support/search_fakes.dart';

LibraryBook book(
  String id,
  String title, {
  String? author,
  String? sourceId,
  String? sourceUrl,
}) => LibraryBook(
  id: id,
  parentId: null,
  sortOrder: 0,
  title: title,
  addedAt: DateTime.utc(2026),
  author: author,
  sourceId: sourceId,
  sourceUrl: sourceUrl,
);

SearchResultVm row(
  String id,
  String title,
  List<String> authors, {
  String plugin = 'mock-store',
  SearchBadge? badge,
}) => SearchResultVm(
  source: SearchSource.plugin(id: plugin, displayName: 'Mock Store'),
  itemId: id,
  title: title,
  authors: authors,
  badge: badge ?? SearchBadge.credit(1),
);

LibraryMatch? match(
  LibraryDuplicateIndex index,
  String title,
  List<String> authors, {
  String id = 'x',
}) => index.match(
  pluginId: 'mock-store',
  itemId: id,
  title: title,
  authors: authors,
);

/// A plugin searcher answering fixed rows.
final class _Rows implements SourceSearcher {
  _Rows(this.rows);
  final List<SearchResultVm> rows;
  @override
  SearchSource get source => rows.first.source;
  @override
  Future<SourceResults> search(String query, CancelToken cancel) async =>
      SourceResults(rows);
}

void main() {
  late LibraryDatabase db;
  late DriftLibraryRepository repo;
  late LibrarySearchSource source;

  setUp(() {
    db = LibraryDatabase(NativeDatabase.memory());
    repo = DriftLibraryRepository(db);
    source = LibrarySearchSource.repository(repo);
  });
  tearDown(() => db.close());

  Future<List<SearchResultVm>> run(String q, [CancelToken? c]) async =>
      (await source.search(q, c ?? CancelToken())).items;

  group('LibrarySearchSource', () {
    test('finds books by title and author with the Play badge', () async {
      await repo.createBook(
        const NewBook(title: 'Dracula', author: 'Bram Stoker'),
      );
      await repo.createBook(
        const NewBook(title: 'Emma', author: 'Jane Austen'),
      );
      final byTitle = await run('dracula');
      expect(byTitle.map((r) => r.title), ['Dracula']);
      expect(byTitle.single.badge, SearchBadge.play);
      expect(byTitle.single.source, SearchSource.library);
      expect(byTitle.single.authors, ['Bram Stoker']);
      expect(byTitle.single.libraryBookId, byTitle.single.itemId);
      expect((await run('stoker')).map((r) => r.title), ['Dracula']);
    });

    test('folds case and diacritics like the library screen', () async {
      await repo.createBook(
        const NewBook(title: 'Les Misérables', author: 'Victor Hugo'),
      );
      await repo.createBook(const NewBook(title: 'Émile', author: 'Rousseau'));
      expect((await run('MISERABLES')).map((r) => r.title), ['Les Misérables']);
      expect((await run('emile')).map((r) => r.title), ['Émile']);
      expect((await run('Misérables')).map((r) => r.title), ['Les Misérables']);
    });

    test('no match gives an empty answer; folders are not rows', () async {
      await repo.createFolder(title: 'Dracula shelf');
      await repo.createBook(const NewBook(title: 'Emma'));
      expect(await run('zzz'), isEmpty);
      expect(await run('dracula'), isEmpty);
    });

    test('is limited and keeps the library ranking', () async {
      for (var i = 0; i < 60; i++) {
        await repo.createBook(
          NewBook(title: 'Tale ${i.toString().padLeft(2, '0')}'),
        );
      }
      final rows = await run('tale');
      expect(rows, hasLength(librarySearchLimit));
      expect(rows.first.title, 'Tale 00');
    });

    test('a book with missing files is still listed', () async {
      await repo.createBook(const NewBook(title: 'Lost Book'));
      expect((await run('lost')).single.badge, SearchBadge.play);
    });

    test('a cancelled call answers nothing', () async {
      await repo.createBook(const NewBook(title: 'Dracula'));
      final token = CancelToken()..cancel();
      expect(await run('dracula', token), isEmpty);
      final late = CancelToken();
      final future = run('dracula', late);
      late.cancel();
      expect(await future, isEmpty);
    });

    test('a failing library search is a failure of the section', () {
      final failing = LibrarySearchSource(
        (q, {limit}) async => throw StateError('db'),
      );
      expect(failing.search('dracula', CancelToken()), throwsStateError);
    });
  });

  group('duplicate matcher', () {
    final stoker = book(
      'b1',
      'Dracula',
      author: 'Bram Stoker',
      sourceId: 'mock-store',
      sourceUrl: pluginBookSourceUrl('mock-store', 'b1'),
    );
    final index = LibraryDuplicateIndex.fromBooks([
      stoker,
      book('b2', 'Les Misérables', author: 'Victor Hugo'),
      book('b3', 'Emma', author: 'Jane Austen'),
      book('b4', 'Dracula'),
      book('b5', 'Good Omens', author: 'Neil Gaiman'),
    ]);

    test('exact: same plugin and item id, whatever the text', () {
      expect(
        match(index, 'Something else', ['Nobody'], id: 'b1'),
        const LibraryMatch(LibraryMatchKind.exact, 'b1'),
      );
    });

    test('exact needs the same plugin and a source id that agrees', () {
      expect(index.match(pluginId: 'other', itemId: 'b1', title: 'x'), isNull);
      final odd = LibraryDuplicateIndex.fromBooks([
        book(
          'z',
          'Zed',
          sourceId: 'other',
          sourceUrl: pluginBookSourceUrl('mock-store', 'q'),
        ),
      ]);
      expect(
        odd.match(pluginId: 'mock-store', itemId: 'q', title: 'Zed'),
        isNull,
      );
    });

    test('source url round-trips, odd ids included', () {
      final url = pluginBookSourceUrl('org.golpo.mockstore', 'a b/c');
      expect(parsePluginBookSourceUrl(url), (
        pluginId: 'org.golpo.mockstore',
        itemId: 'a b/c',
      ));
      expect(parsePluginBookSourceUrl('https://x/y'), isNull);
      expect(parsePluginBookSourceUrl(null), isNull);
      expect(parsePluginBookSourceUrl('golpo://plugin/p/book/'), isNull);
    });

    test('fuzzy: case, punctuation and whitespace are folded', () {
      expect(
        match(index, 'DRACULA!', ['bram  STOKER.']),
        const LibraryMatch(LibraryMatchKind.possible, 'b1'),
      );
    });

    test('fuzzy: diacritics are folded', () {
      expect(match(index, 'Les Miserables', ['Victor Hugo'])?.bookId, 'b2');
      expect(match(index, 'Les Misérables', ['Víctor Hugó'])?.bookId, 'b2');
    });

    test('title only or author only is not a hint', () {
      expect(match(index, 'Dracula', ['Someone Else']), isNull);
      expect(match(index, 'Another Title', ['Jane Austen']), isNull);
      expect(match(index, 'Dracula', const []), isNull);
      expect(match(index, 'Dracula', ['']), isNull);
      // A library book with no author never matches by title alone.
      expect(
        LibraryDuplicateIndex.fromBooks(
          [book('n', 'Solo')],
        ).match(pluginId: 'p', itemId: 'i', title: 'Solo', authors: ['Anyone']),
        isNull,
      );
    });

    test('author order and multiple authors', () {
      expect(match(index, 'Emma', ['Stoker, Jane']), isNull);
      expect(match(index, 'Emma', ['Austen, Jane']), isNull);
      expect(
        match(index, 'Good Omens', ['Terry Pratchett', 'Neil Gaiman'])?.bookId,
        'b5',
      );
      expect(match(index, 'Good Omens', ['Terry Pratchett']), isNull);
    });

    test('subtitles, articles and suffixes are not folded (no hint)', () {
      expect(match(index, 'Dracula: A Novel', ['Bram Stoker']), isNull);
      expect(match(index, 'The Dracula', ['Bram Stoker']), isNull);
      expect(match(index, 'Dracula (Unabridged)', ['Bram Stoker']), isNull);
    });

    test('a 5,000 book library indexes and matches in bounded time', () {
      final big = [
        for (var i = 0; i < 5000; i++)
          book('id$i', 'Title $i', author: 'Author ${i % 50}'),
      ];
      final watch = Stopwatch()..start();
      final bigIndex = LibraryDuplicateIndex.fromBooks(big);
      for (var i = 0; i < 1000; i++) {
        bigIndex.match(
          pluginId: 'p',
          itemId: 'n$i',
          title: 'Title ${i * 5}',
          authors: ['Author ${(i * 5) % 50}'],
        );
      }
      expect(watch.elapsedMilliseconds, lessThan(budgetOf(2000)));
      expect(
        bigIndex
            .match(
              pluginId: 'p',
              itemId: 'q',
              title: 'Title 77',
              authors: ['Author 27'],
            )
            ?.bookId,
        'id77',
      );
    });
  });

  group('annotated rows', () {
    final exactRow = row('b1', 'Dracula', ['Bram Stoker']);

    test('exact becomes the library row; the position is kept', () {
      final m = exactRow.withLibraryMatch(
        const LibraryMatch(LibraryMatchKind.exact, 'lib-1'),
      );
      expect(m.badge, SearchBadge.inLibrary);
      expect(m.badge!.label, 'In your library');
      expect(m.libraryBookId, 'lib-1');
      expect(m.itemId, 'b1');
      expect(
        m.spokenLabel,
        'Dracula, Bram Stoker, Mock Store, already in your library',
      );
    });

    test('a hint never changes the badge or the action', () {
      final m = exactRow.withLibraryMatch(
        const LibraryMatch(LibraryMatchKind.possible, 'lib-1'),
      );
      expect(m.badge, SearchBadge.credit(1));
      expect(m.libraryBookId, isNull);
      expect(m.libraryHint, 'Possibly in your library');
      expect(
        m.spokenLabel,
        'Dracula, Bram Stoker, Mock Store, 1 credit, '
        'possibly already in your library',
      );
      expect(m.spokenLabel, contains('already in your library'));
    });
  });

  group('DuplicateHintingSearcher', () {
    late FakeClock clock;
    final stoker = book(
      'lib-1',
      'Dracula',
      author: 'Bram Stoker',
      sourceId: 'mock-store',
      sourceUrl: pluginBookSourceUrl('mock-store', 'b1'),
    );

    setUp(() => clock = FakeClock());

    test('hints rows, keeps order, reads the library once per query', () async {
      var loads = 0;
      final snaps = LibraryIndexSnapshots(
        clock: clock,
        loadBooks: () async {
          loads++;
          return [stoker, book('lib-2', 'Emma', author: 'Jane Austen')];
        },
      );
      final rows = [
        row('b0', 'Other', ['X']),
        row('b1', 'Dracula', ['Bram Stoker']),
        row('b2', 'EMMA', ['jane austen']),
      ];
      final a = DuplicateHintingSearcher(_Rows(rows), snaps);
      final b = DuplicateHintingSearcher(
        _Rows([
          row('p1', 'Emma', ['Jane Austen'], plugin: 'other'),
        ]),
        snaps,
      );
      final out = (await a.search('q', CancelToken())).items;
      await b.search('q', CancelToken());
      expect(loads, 1);
      expect(out.map((r) => r.itemId), ['b0', 'b1', 'b2']);
      expect(out[0].libraryMatch, isNull);
      expect(out[1].libraryMatch, LibraryMatchKind.exact);
      expect(out[1].badge, SearchBadge.inLibrary);
      expect(out[2].libraryMatch, LibraryMatchKind.possible);
      expect(out[2].badge, SearchBadge.credit(1));
    });

    test('a failing library lookup yields rows without hints', () async {
      final snaps = LibraryIndexSnapshots(
        clock: clock,
        loadBooks: () async => throw StateError('db gone'),
      );
      final rows = [
        row('b1', 'Dracula', ['Bram Stoker']),
      ];
      final out = await DuplicateHintingSearcher(
        _Rows(rows),
        snaps,
      ).search('q', CancelToken());
      expect(out.items, rows);
    });

    test('a slow library lookup times out without hints or error', () async {
      final never = Completer<Iterable<LibraryBook>>();
      final snaps = LibraryIndexSnapshots(
        clock: clock,
        loadBooks: () => never.future,
      );
      final rows = [
        row('b1', 'Dracula', ['Bram Stoker']),
      ];
      final future = DuplicateHintingSearcher(
        _Rows(rows),
        snaps,
      ).search('q', CancelToken());
      await settle();
      clock.advance(const Duration(seconds: 3));
      expect((await future).items, rows);
    });

    test('a failed snapshot is retried on the next query', () async {
      var fail = true;
      final snaps = LibraryIndexSnapshots(
        clock: clock,
        loadBooks: () async => fail ? throw StateError('x') : [stoker],
      );
      final searcher = DuplicateHintingSearcher(
        _Rows([
          row('b1', 'Dracula', ['Bram Stoker']),
        ]),
        snaps,
      );
      expect(
        (await searcher.search('q', CancelToken())).items.single.libraryMatch,
        isNull,
      );
      fail = false;
      expect(
        (await searcher.search('q', CancelToken())).items.single.libraryMatch,
        LibraryMatchKind.exact,
      );
    });

    test('plugin errors still reach the coordinator', () {
      final snaps = LibraryIndexSnapshots(
        clock: clock,
        loadBooks: () async => [],
      );
      final failing = DuplicateHintingSearcher(_Failing(), snaps);
      expect(
        failing.search('q', CancelToken()),
        throwsA(isA<SearchSourceFailure>()),
      );
    });
  });

  group('coordinator robustness', () {
    test(
      'the library section still appears when the plugin list fails',
      () async {
        await repo.createBook(const NewBook(title: 'Dracula'));
        final clock = FakeClock();
        final coordinator = SearchCoordinator(
          clock: clock,
          candidates: () => throw StateError('plugin list broke'),
          fallbackLibrary: SearchCandidate.library(source),
        );
        addTearDown(coordinator.dispose);
        coordinator.search(QueryIssued('dracula', 1, CancelToken()));
        for (var i = 0; i < 50; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
          if (coordinator.state.stateOf('library')?.status ==
              SourceStatus.results) {
            break;
          }
        }
        expect(coordinator.state.sections.map((s) => s.source.id), ['library']);
        expect(
          coordinator.state.stateOf('library')!.results.single.title,
          'Dracula',
        );
      },
    );
  });
}

final class _Failing implements SourceSearcher {
  @override
  SearchSource get source =>
      const SearchSource.plugin(id: 'mock-store', displayName: 'Mock Store');
  @override
  Future<SourceResults> search(String query, CancelToken cancel) async =>
      throw const SearchSourceFailure(SourceStatus.needsSignIn);
}
