@Tags(['perf'])
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:golpo_bdd/performance_budget.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/large_library.dart';

/// Add-library 1.14: a library of 5,000 books, in a real database file, must
/// open its first screen within one second (library-persistence, "Library
/// scales to large collections") and search without blocking typing.
///
/// Budgets: the design states one second for the first screen of rows. It
/// states no number for the other queries, so they use the same one-second
/// bound as the first screen for list pages and 250 ms (the budget the
/// library already uses for a level listing) for search, which runs on every
/// keystroke. Budgets go through `budget()` (the one shared CI allowance).
const _pageSize = 30;
const _runs = 7;
const _listBudget = Duration(seconds: 1);
const _searchBudget = Duration(milliseconds: 250);

/// Prints a measurement so it shows in the log (the test zone captures it).
void report(String line) => Zone.current.print(line);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Directory dir;
  late File file;
  late LibraryDatabase db;
  late DriftLibraryRepository repo;
  late SeededLibrary seeded;

  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('golpo_perf_lib_');
    file = File('${dir.path}/library.sqlite');
    final sw = Stopwatch()..start();
    final seedDb = LibraryDatabase(NativeDatabase(file));
    seeded = await seedLargeLibrary(seedDb);
    await seedDb.close();
    // Reopen: queries run on a fresh connection with a cold page cache.
    db = LibraryDatabase(NativeDatabase(file));
    repo = DriftLibraryRepository(db);
    report(
      'perf: seeded ${seeded.bookCount} books, ${seeded.folderIds.length} '
      'folders in ${sw.elapsedMilliseconds} ms '
      '(${(file.lengthSync() / 1024).round()} KiB on disk)',
    );
  });
  tearDownAll(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  Future<int> medianMs<T>(
    String label,
    Duration limit,
    Future<T> Function() run, {
    void Function(T)? check,
  }) async {
    final first = Stopwatch()..start();
    final firstResult = await run();
    first.stop();
    check?.call(firstResult);
    await run(); // warm-up
    final samples = <int>[];
    for (var i = 0; i < _runs; i++) {
      final sw = Stopwatch()..start();
      await run();
      sw.stop();
      samples.add(sw.elapsedMicroseconds);
    }
    samples.sort();
    final median = samples[_runs ~/ 2];
    report(
      'perf: $label: median ${(median / 1000).toStringAsFixed(2)} ms '
      '(max ${(samples.last / 1000).toStringAsFixed(2)}, first/cold '
      '${(first.elapsedMicroseconds / 1000).toStringAsFixed(2)}) '
      'budget ${budget(limit).inMilliseconds} ms',
    );
    expect(
      Duration(microseconds: median),
      lessThan(budget(limit)),
      reason: label,
    );
    return median;
  }

  test('the seeded library has the intended spread', () async {
    expect(seeded.bookCount, 5000);
    expect(seeded.rootBookCount, greaterThan(1000));
    expect(seeded.finishedCount, greaterThan(300));
    expect(seeded.withProgressCount, greaterThan(800));
    final books = await db
        .customSelect("SELECT count(*) c FROM items WHERE kind = 'book'")
        .getSingle();
    expect(books.read<int>('c'), 5000);
    final multi = await db
        .customSelect(
          'SELECT count(*) c FROM (SELECT book_id FROM book_parts '
          'GROUP BY book_id HAVING count(*) > 1)',
        )
        .getSingle();
    expect(multi.read<int>('c'), greaterThan(1000));
  });

  group('first page of the root list', () {
    for (final sort in LibrarySort.values) {
      test('${sort.name} order', () async {
        await medianMs(
          'root first page, ${sort.name}',
          _listBudget,
          () => repo.listChildrenSorted(null, sort, limit: _pageSize),
          check: (r) => expect(r, hasLength(_pageSize)),
        );
      });
    }
  });

  group('deeper pages', () {
    for (final sort in LibrarySort.values) {
      test('${sort.name} order, offset 1000', () async {
        await medianMs(
          'root deep page (offset 1000), ${sort.name}',
          _listBudget,
          () => repo.listChildrenSorted(
            null,
            sort,
            offset: 1000,
            limit: _pageSize,
          ),
          check: (r) => expect(r, hasLength(_pageSize)),
        );
      });
    }
  });

  test('a folder listing', () async {
    await medianMs(
      'busiest folder first page, title',
      _listBudget,
      () => repo.listChildrenSorted(
        seeded.busiestFolderId,
        LibrarySort.title,
        limit: _pageSize,
      ),
      check: (r) => expect(r, isNotEmpty),
    );
  });

  group('search', () {
    Future<void> search(
      String label,
      String query, {
      int offset = 0,
      required Object hits,
    }) async {
      await medianMs(
        'search $label',
        _searchBudget,
        () => repo.searchLibrary(query, offset: offset, limit: _pageSize),
        check: (r) => expect(r.length, hits),
      );
    }

    test(
      'prefix',
      () => search('prefix "the silent"', 'the silent', hits: greaterThan(0)),
    );
    test(
      'mid-word',
      () => search('mid-word "ilen"', 'ilen', hits: greaterThan(0)),
    );
    test('no match', () => search('no match', 'zzzxq', hits: 0));
    test(
      'common term, first page',
      () => search('common term "the"', 'the', hits: _pageSize),
    );
    test(
      'common term, deep page',
      () => search(
        'common term "the" offset 1000',
        'the',
        offset: 1000,
        hits: _pageSize,
      ),
    );
    test(
      'diacritics folded',
      () => search('"cafe"', 'cafe', hits: greaterThan(0)),
    );
    test(
      'non-Latin',
      () => search('Bangla "পথের"', 'পথের', hits: greaterThan(0)),
    );
    test(
      'author',
      () => search('author "rahman"', 'rahman', hits: greaterThan(0)),
    );
  });

  group('query plans', () {
    Future<String> plan(String sql, List<Variable<Object>> vars) async {
      final rows = await db
          .customSelect('EXPLAIN QUERY PLAN $sql', variables: vars)
          .get();
      final text = rows.map((r) => r.read<String>('detail')).join(' | ');
      report('perf: plan: $text');
      return text;
    }

    const listSql =
        'SELECT i.* FROM items i '
        'LEFT JOIN progress p ON p.book_id = i.id '
        'WHERE i.parent_id IS ?1 ORDER BY ';

    test('every order reads a level through the parent index', () async {
      for (final order in [
        'i.sort_order, i.id LIMIT 30 OFFSET 0',
        "i.kind = 'book', i.title_normalized, i.title, i.id LIMIT 30 OFFSET 0",
        "i.kind = 'book', i.added_at DESC, i.title_normalized, i.title, i.id "
            'LIMIT 30 OFFSET 0',
        "i.kind = 'book', p.last_played_at IS NULL, p.last_played_at DESC, "
            'i.title_normalized, i.title, i.id LIMIT 30 OFFSET 0',
      ]) {
        final p = await plan('$listSql$order', const [Variable<String>(null)]);
        expect(p, contains('SEARCH i USING INDEX items_parent_order'));
        expect(p, isNot(contains('SCAN i')));
      }
    });

    test('recently played joins progress by its primary key', () async {
      final p = await plan(
        '${listSql}i.kind = \'book\', p.last_played_at IS NULL, '
        'p.last_played_at DESC, i.title_normalized, i.title, i.id '
        'LIMIT 30 OFFSET 0',
        const [Variable<String>(null)],
      );
      expect(p, contains('SEARCH p USING'));
    });

    test('search is one pass over items, with no per-row subquery', () async {
      final p = await plan(
        'SELECT i.* FROM items i WHERE instr(i.title_normalized, ?1) > 0 '
        "OR (i.kind = 'book' AND instr(i.author_normalized, ?1) > 0) "
        "ORDER BY i.kind = 'book', i.title_normalized, i.title, i.id "
        'LIMIT 30 OFFSET 0',
        const [Variable<String>('the')],
      );
      expect('SCAN'.allMatches(p), hasLength(1));
      expect(p, isNot(contains('SUBQUERY')));
    });

    test('the seeded plans are the real repository queries', () async {
      // Guards the SQL copy above against drifting from the repository.
      final page = await repo.listChildrenSorted(
        null,
        LibrarySort.manual,
        limit: 30,
      );
      final copy = await db
          .customSelect(
            '${listSql}i.sort_order, i.id LIMIT 30 OFFSET 0',
            variables: const [Variable<String>(null)],
          )
          .get();
      expect(
        [for (final r in copy) r.read<String>('id')],
        [for (final i in page) i.id],
      );
    });
  });
}
