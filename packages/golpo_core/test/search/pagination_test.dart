import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:test/test.dart';

import '../support/fake_plugin_port.dart';
import '../support/search_fakes.dart';

/// One page of [count] distinct items of the plugin [name].
PluginSearchPageAnswer page(
  String name,
  int number,
  int count, {
  String? next,
  int offset = 0,
}) => PluginSearchPageAnswer(
  PluginSearchPage(
    items: [
      for (var i = 0; i < count; i++) testItem('$name-$number-${i + offset}'),
    ],
    nextPage: next,
  ),
);

void main() {
  late FakeClock clock;
  late FakeSequence seq;
  late List<SearchCandidate> candidates;
  late RecordingSearchLog log;
  late SearchCoordinator coordinator;
  late List<SearchState> emitted;
  late StreamSubscription<SearchState> sub;
  var generation = 0;

  setUp(() {
    clock = FakeClock();
    seq = FakeSequence();
    candidates = [];
    generation = 0;
    log = RecordingSearchLog();
    coordinator = SearchCoordinator(
      clock: clock,
      candidates: () => candidates,
      log: log,
    );
    emitted = [];
    sub = coordinator.states.listen(emitted.add);
  });

  tearDown(() async {
    coordinator.dispose();
    await sub.cancel();
  });

  /// A plugin whose page [n] (token `p<n>`, page 1 has no token) is answered
  /// by [answer] (default: [pages] pages of 20 items).
  PluginBackedSearcher plugin(
    String name, {
    int pages = 3,
    int ms = 10,
    PluginSearchAnswer Function(String query, String? token)? answer,
  }) {
    final id = name.toLowerCase().replaceAll(' ', '-');
    final fake = PluginBackedSearcher(
      SearchSource.plugin(id: id, displayName: name),
      clock: clock,
      sequence: seq,
      latency: Duration(milliseconds: ms),
      log: log,
      answer: (q) => page(id, 1, 20, next: pages > 1 ? 'p2' : null),
      answerPage:
          answer ??
          (q, token) {
            final n = token == null ? 1 : int.parse(token.substring(1));
            return page(id, n, 20, next: n < pages ? 'p${n + 1}' : null);
          },
    );
    candidates.add(
      SearchCandidate.plugin(
        fake,
        enabled: true,
        capabilities: const {PluginCapability.search},
      ),
    );
    return fake;
  }

  QueryIssued issue(String text) {
    final q = QueryIssued(text, ++generation, CancelToken());
    coordinator.search(q);
    return q;
  }

  Future<void> ms(int n) => advanceGradually(clock, Duration(milliseconds: n));

  SourceState section(PluginBackedSearcher f) =>
      coordinator.state.stateOf(f.source.id)!;

  bool more(PluginBackedSearcher f) =>
      coordinator.loadMore(f.source.id, generation: generation);

  Future<PluginBackedSearcher> searched(
    String name, {
    int pages = 3,
    PluginSearchAnswer Function(String query, String? token)? answer,
  }) async {
    final f = plugin(name, pages: pages, answer: answer);
    issue('dracula');
    await ms(50);
    return f;
  }

  group('loading the next page', () {
    test('sends the plugin token and appends below the shown items', () async {
      final f = await searched('Paged Store');
      expect(section(f).results, hasLength(20));
      expect(section(f).nextPage, 'p2');
      expect(section(f).canLoadMore, isTrue);

      expect(more(f), isTrue);
      expect(section(f).loadingMore, isTrue);
      expect(section(f).results, hasLength(20), reason: 'items stay');
      expect(section(f).canLoadMore, isFalse);
      await ms(50);

      final call = f.calls.last;
      expect([call.query, call.page], ['dracula', 'p2']);
      final ids = section(f).results.map((r) => r.itemId).toList();
      expect(ids, hasLength(40));
      expect(ids.first, 'paged-store-1-0');
      expect(ids[20], 'paged-store-2-0');
      expect(section(f).nextPage, 'p3');
      expect(section(f).loadingMore, isFalse);
      expect(section(f).status, SourceStatus.results);
    });

    test('the last page clears the token and hides the control', () async {
      final f = await searched('Paged Store', pages: 2);
      expect(more(f), isTrue);
      await ms(50);
      expect(section(f).nextPage, isNull);
      expect(section(f).canLoadMore, isFalse);
      expect(sectionFooterAction(section(f)), isNull);
      expect(more(f), isFalse, reason: 'no token, no request');
      expect(f.calls, hasLength(2));
    });

    test('a single-page answer never offers Show more', () async {
      final f = await searched('Paged Store', pages: 1);
      expect(section(f).nextPage, isNull);
      expect(sectionFooterAction(section(f)), isNull);
      expect(more(f), isFalse);
    });

    test('footer wording follows the state', () async {
      final f = await searched('Paged Store');
      expect(sectionFooterAction(section(f)), 'Show more');
      more(f);
      expect(sectionFooterMessage(section(f)), 'Loading more');
      expect(sectionFooterAction(section(f)), isNull);
    });

    test('a double tap sends one request', () async {
      final f = await searched('Paged Store');
      expect(more(f), isTrue);
      expect(more(f), isFalse);
      await ms(50);
      expect(f.calls.where((c) => c.page == 'p2'), hasLength(1));
      expect(section(f).results, hasLength(40));
    });

    test('paging one source leaves the others alone', () async {
      final a = await searched('Store A');
      final b = plugin('Store B');
      issue('dracula');
      await ms(50);
      final before = section(b);
      expect(more(a), isTrue);
      await ms(50);
      expect(section(b), before);
      expect(b.calls.where((c) => c.page != null), isEmpty);
      expect(coordinator.state.sections.map((s) => s.source.id), [
        'store-a',
        'store-b',
      ]);
    });

    test('items already shown are dropped and counted', () async {
      final f = await searched(
        'Paged Store',
        answer: (q, token) => token == null
            ? page('paged-store', 1, 20, next: 'p2')
            : PluginSearchPageAnswer(
                PluginSearchPage(
                  items: [
                    testItem('paged-store-1-3'),
                    testItem('paged-store-1-4'),
                    testItem('new-1'),
                  ],
                  nextPage: 'p3',
                ),
              ),
      );
      more(f);
      await ms(50);
      final ids = section(f).results.map((r) => r.itemId).toList();
      expect(ids, hasLength(21));
      expect(ids.last, 'new-1');
      expect(ids.toSet(), hasLength(21));
      final entry = log.entries.singleWhere(
        (e) => e.message.contains('already shown'),
      );
      expect(entry.counts, {'duplicates': 2});
    });

    test('the library is a single capped list without pages', () async {
      final library = FakeSearcher(
        SearchSource.library,
        clock: clock,
        sequence: seq,
      );
      candidates.add(SearchCandidate.library(library));
      issue('dracula');
      await ms(50);
      expect(coordinator.state.stateOf('library')?.nextPage, isNull);
      expect(coordinator.loadMore('library', generation: generation), isFalse);
    });
  });

  group('tokens belong to one query and one source', () {
    test('a new query starts from page one and drops the old token', () async {
      final f = await searched('Paged Store');
      more(f);
      issue('stoker');
      await ms(100);
      final stoker = f.calls.where((c) => c.query == 'stoker').single;
      expect(stoker.page, isNull);
      expect(
        f.calls.every((c) => c.query == 'dracula' || c.page == null),
        isTrue,
      );
      expect(section(f).results.map((r) => r.itemId).first, 'paged-store-1-0');
      expect(section(f).results, hasLength(20));
      expect(section(f).nextPage, 'p2');
    });

    test(
      'a page load pending for the old query is cancelled and discarded',
      () async {
        final f = await searched('Paged Store');
        more(f);
        final pending = f.calls.last;
        expect(pending.page, 'p2');
        issue('stoker');
        await ms(1);
        expect(pending.cancel.isCancelled, isTrue);
        expect(pending.cancelledWhilePending, isTrue);
        await ms(200);
        // The cancelled call answered late, but nothing of it is shown.
        expect(section(f).results, hasLength(20));
        expect(coordinator.state.query, 'stoker');
        expect(section(f).loadingMore, isFalse);
      },
    );

    test('a loadMore for an older generation is refused', () async {
      final f = await searched('Paged Store');
      final old = generation;
      issue('stoker');
      await ms(50);
      expect(coordinator.loadMore(f.source.id, generation: old), isFalse);
      expect(f.calls.where((c) => c.page != null), isEmpty);
    });

    test('a token is never sent to another source', () async {
      final a = plugin('Store A');
      final b = plugin(
        'Store B',
        answer: (q, token) => page('store-b', 1, 5, next: 'b-token'),
      );
      issue('dracula');
      await ms(50);
      more(a);
      more(b);
      await ms(50);
      expect(a.calls.where((c) => c.page != null).map((c) => c.page), ['p2']);
      expect(b.calls.where((c) => c.page != null).map((c) => c.page), [
        'b-token',
      ]);
      expect(coordinator.loadMore('nobody', generation: generation), isFalse);
    });

    test('a retry of the whole section restarts at page one', () async {
      var fail = true;
      final f = await searched(
        'Paged Store',
        answer: (q, token) => token == null && fail
            ? const PluginSearchRefusal(SourceStatus.failed)
            : page('paged-store', 1, 20, next: 'p2'),
      );
      expect(section(f).status, SourceStatus.failed);
      fail = false;
      expect(coordinator.retry(f.source.id, generation: generation), isTrue);
      await ms(50);
      expect(f.calls.last.page, isNull);
      expect(section(f).nextPage, 'p2');
    });
  });

  group('a failed page keeps what is shown', () {
    for (final (name, answer, status) in [
      (
        'network',
        const PluginSearchRefusal(SourceStatus.failed),
        SourceStatus.failed,
      ),
      (
        'offline',
        const PluginSearchRefusal(SourceStatus.offline),
        SourceStatus.offline,
      ),
      (
        'sign-in',
        const PluginSearchRefusal(SourceStatus.needsSignIn),
        SourceStatus.needsSignIn,
      ),
      (
        'invalid response',
        const PluginSearchRefusal(SourceStatus.invalidResponse),
        SourceStatus.invalidResponse,
      ),
    ]) {
      test(
        '$name: items and token stay, the failure is its own state',
        () async {
          var failing = true;
          final f = await searched(
            'Paged Store',
            answer: (q, token) => token == 'p2' && failing
                ? answer
                : page('paged-store', token == null ? 1 : 2, 20, next: 'p2'),
          );
          more(f);
          await ms(50);
          final s = section(f);
          expect(s.status, SourceStatus.results);
          expect(s.results, hasLength(20));
          expect(s.nextPage, 'p2');
          expect(s.pagingFailure, status);
          expect(s.loadingMore, isFalse);
          expect(sectionFooterMessage(s), 'Could not load more');
          expect(sectionFooterAction(s), 'Try again');
          expect(s.hasProblem, isFalse, reason: 'not a section failure');

          // "Try again" repeats the same page with the same token.
          failing = false;
          expect(more(f), isTrue);
          expect(section(f).pagingFailure, isNull);
          await ms(50);
          expect(f.calls.where((c) => c.page == 'p2'), hasLength(2));
          expect(section(f).results, hasLength(40));
          expect(section(f).pagingFailure, isNull);
        },
      );
    }

    test(
      'a rate-limited page waits for the back-off before the retry',
      () async {
        var limited = true;
        final f = await searched(
          'Paged Store',
          answer: (q, token) => token == 'p2' && limited
              ? const PluginSearchRefusal(
                  SourceStatus.rateLimited,
                  retryAfterSeconds: 30,
                )
              : page(
                  'paged-store',
                  token == null ? 1 : 2,
                  20,
                  next: token == null ? 'p2' : 'p3',
                ),
        );
        more(f);
        await ms(50);
        expect(section(f).pagingFailure, SourceStatus.rateLimited);
        expect(section(f).retryAfterSeconds, 30);
        expect(sectionFooterActionEnabled(section(f)), isFalse);
        final sent = f.calls.length;

        limited = false;
        await ms(10000);
        more(f);
        await ms(50);
        expect(
          f.calls,
          hasLength(sent),
          reason: 'not sent before the wait ends',
        );
        expect(section(f).pagingFailure, SourceStatus.rateLimited);
        expect(section(f).results, hasLength(20));

        await ms(30000);
        more(f);
        await ms(50);
        expect(f.calls, hasLength(sent + 1));
        expect(f.calls.last.page, 'p2');
        expect(section(f).results, hasLength(40));
      },
    );

    test(
      'a page that misses the deadline times out and is discarded',
      () async {
        final f = await searched('Paged Store');
        f.latency = const Duration(seconds: 20);
        more(f);
        await ms(15100);
        expect(section(f).pagingFailure, SourceStatus.timedOut);
        expect(section(f).results, hasLength(20));
        expect(section(f).nextPage, 'p2');
        expect(f.calls.last.cancel.isCancelled, isTrue);
        await ms(10000);
        expect(
          section(f).results,
          hasLength(20),
          reason: 'late answer dropped',
        );
        f.latency = const Duration(milliseconds: 10);
        expect(more(f), isTrue);
        await ms(50);
        expect(section(f).results, hasLength(40));
      },
    );
  });

  group('hostile paging ends instead of looping', () {
    test('a page that repeats its token is the last page', () async {
      final f = await searched(
        'Paged Store',
        answer: (q, token) =>
            page('paged-store', token == null ? 1 : 2, 20, next: 'p2'),
      );
      more(f);
      await ms(50);
      // Page 2 carried 'p2' again: following it would loop.
      expect(section(f).nextPage, isNull);
      expect(more(f), isFalse);
      expect(f.calls.where((c) => c.page != null), hasLength(1));
    });

    test('a token cycling back later also ends paging', () async {
      final f = await searched(
        'Paged Store',
        answer: (q, token) => switch (token) {
          null => page('s', 1, 5, next: 'a'),
          'a' => page('s', 2, 5, next: 'b'),
          _ => page('s', 3, 5, next: 'a'),
        },
      );
      more(f);
      await ms(50);
      more(f);
      await ms(50);
      expect(section(f).results, hasLength(15));
      expect(section(f).nextPage, isNull);
    });

    test('an empty page with a token is the last page', () async {
      final f = await searched(
        'Paged Store',
        answer: (q, token) => token == null
            ? page('s', 1, 20, next: 'p2')
            : const PluginSearchPageAnswer(
                PluginSearchPage(items: [], nextPage: 'p3'),
              ),
      );
      more(f);
      await ms(50);
      expect(section(f).results, hasLength(20));
      expect(section(f).nextPage, isNull);
      expect(section(f).pagingFailure, isNull);
    });

    test('a page of only repeated items is the last page', () async {
      final f = await searched(
        'Paged Store',
        answer: (q, token) =>
            page('s', 1, 20, next: token == null ? 'p2' : 'p3'),
      );
      more(f);
      await ms(50);
      expect(section(f).results, hasLength(20));
      expect(section(f).nextPage, isNull);
    });

    test('a token over the contract limit offers no paging', () async {
      final tooLong = 'x' * (ContractLimits.pageTokenMaxLength + 1);
      final f = await searched(
        'Paged Store',
        answer: (q, token) => page('s', 1, 20, next: tooLong),
      );
      expect(section(f).results, hasLength(20));
      expect(section(f).nextPage, isNull);
      expect(more(f), isFalse);
      expect(
        log.entries.where((e) => e.message.contains('token unusable')),
        hasLength(1),
      );
    });

    test('an empty token string offers no paging', () async {
      final f = await searched(
        'Paged Store',
        answer: (q, token) => page('s', 1, 20, next: ''),
      );
      expect(section(f).nextPage, isNull);
    });

    test(
      'a plugin that never runs out of pages stops at the section limit',
      () async {
        var n = 0;
        final f = await searched(
          'Paged Store',
          answer: (q, token) {
            n++;
            return page('s', n, 50, next: 't$n');
          },
        );
        var taps = 0;
        while (more(f) && taps < 100) {
          taps++;
          await ms(50);
        }
        expect(section(f).results, hasLength(searchSectionItemLimit));
        expect(section(f).nextPage, isNull);
        expect(taps, lessThan(25));
      },
    );
  });

  group('hints and lifecycle', () {
    test('page two rows get library hints', () async {
      final f = plugin('Paged Store');
      candidates.removeLast();
      final snapshots = LibraryIndexSnapshots(
        clock: clock,
        loadBooks: () async => [
          LibraryBook(
            id: 'b1',
            parentId: null,
            sortOrder: 0,
            title: 'Title paged-store-2-3',
            addedAt: DateTime.utc(2026),
            author: 'Author',
          ),
        ],
      );
      candidates.add(
        SearchCandidate.plugin(
          DuplicateHintingSearcher(f, snapshots),
          enabled: true,
          capabilities: const {PluginCapability.search},
        ),
      );
      issue('dracula');
      await ms(50);
      expect(section(f).nextPage, 'p2');
      expect(section(f).results.every((r) => r.libraryMatch == null), isTrue);
      expect(more(f), isTrue);
      await ms(50);
      final hinted = section(f).results.where((r) => r.libraryMatch != null);
      expect(hinted.map((r) => r.itemId), ['paged-store-2-3']);
      expect(section(f).results, hasLength(40));
      expect(section(f).nextPage, 'p3');
    });

    test('dispose during a page load cancels it and emits nothing', () async {
      final f = await searched('Paged Store');
      more(f);
      await ms(1);
      final pending = f.calls.last;
      final count = emitted.length;
      coordinator.dispose();
      await ms(100);
      expect(pending.cancel.isCancelled, isTrue);
      expect(emitted.length, count);
      expect(more(f), isFalse);
    });
  });
}
