// Counts the calls plugins get (SRD-422): typing, submitting, repeating,
// refreshing, going back, and what makes a remembered answer worthless.
@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:golpo_core/search/testing.dart';
import 'package:test/test.dart';

import '../support/search_fakes.dart';

const _store = SearchSource.plugin(id: 'store', displayName: 'Store');
const _other = SearchSource.plugin(id: 'other', displayName: 'Other');

PluginSearchPageAnswer _page(List<String> ids, {String? nextPage}) =>
    PluginSearchPageAnswer(
      PluginSearchPage(
        items: [
          for (final id in ids)
            PluginBookItem(
              id: id,
              title: 'Book $id',
              authors: const ['Author'],
              availability: const FreeAvailability(),
            ),
        ],
        nextPage: nextPage,
      ),
    );

void main() {
  late FakeClock clock;
  late FakeSearcher library;
  late PluginBackedSearcher store;
  late PluginBackedSearcher other;
  late FakeSearchConnectivity net;
  late SearchMemory memory;
  late SearchCoordinator coordinator;
  late QueryController controller;
  late List<SearchState> states;
  late PluginSearchAnswer Function(String query, String? page) answer;
  late String version;
  late bool otherIncluded;
  late List<LibraryBook> books;

  SearchCandidate plugin(SourceSearcher s, {bool included = true}) =>
      SearchCandidate.plugin(
        s,
        enabled: true,
        capabilities: const {PluginCapability.search},
        includedInSearch: included,
        revision: version,
      );

  setUp(() {
    clock = FakeClock();
    version = '1.0.0';
    otherIncluded = true;
    books = [];
    states = [];
    answer = (query, page) => _page(['$query-1']);
    library = FakeSearcher(SearchSource.library, clock: clock);
    store = PluginBackedSearcher(
      _store,
      clock: clock,
      answer: (q) => answer(q, null),
      answerPage: (q, p) => answer(q, p),
    );
    other = PluginBackedSearcher(
      _other,
      clock: clock,
      answer: (q) => _page(['o-$q']),
    );
    net = FakeSearchConnectivity();
    memory = SearchMemory(clock: clock);
    final hinted = DuplicateHintingSearcher(
      store,
      LibraryIndexSnapshots(clock: clock, loadBooks: () async => books),
    );
    coordinator = SearchCoordinator(
      clock: clock,
      connectivity: net,
      memory: memory,
      candidates: () => [
        SearchCandidate.library(library),
        plugin(hinted),
        plugin(other, included: otherIncluded),
      ],
    );
    coordinator.states.listen(states.add);
    controller = QueryController(
      clock: clock,
      listener: coordinator.onQueryEvent,
    );
    addTearDown(() async {
      controller.dispose();
      coordinator.dispose();
      await net.dispose();
    });
  });

  Future<void> pass(int ms) => advanceGradually(
    clock,
    Duration(milliseconds: ms),
    step: const Duration(milliseconds: 100),
  );
  Future<void> submit(String text) async {
    controller.submit(text);
    await pass(100);
  }

  List<String> asked() => [for (final c in store.calls) c.query];
  SourceState section([String id = 'store']) => coordinator.state.stateOf(id)!;
  int generation() => coordinator.state.generation;

  group('typing', () {
    test('in a burst asks a plugin once, 2 s after the last key', () async {
      for (var i = 1; i <= 'dracula'.length; i++) {
        controller.onChanged('dracula'.substring(0, i));
        await pass(400);
      }
      expect(library.calls.map((c) => c.query).toSet(), hasLength(6));
      expect(asked(), isEmpty);
      expect(section().status, SourceStatus.idle);
      await pass(1500);
      expect(asked(), isEmpty, reason: '1.9 s');
      await pass(200);
      expect(asked(), ['dracula'], reason: '2.1 s');
      await pass(60000);
      expect(asked(), ['dracula']);
    });

    test('Search asks at once, and the wait asks no second time', () async {
      controller.onChanged('dracula');
      await pass(1000);
      final rows = section('library').results;
      controller.submit('dracula');
      await pass(5000);
      expect(asked(), ['dracula']);
      expect(section('library').results, rows);
      final librarySections = states
          .map((s) => s.stateOf('library')!.status)
          .toList();
      final first = librarySections.indexOf(SourceStatus.results);
      expect(librarySections.skip(first).toSet(), {
        SourceStatus.results,
      }, reason: 'the library rows never go away');
    });

    test('typing on cancels the running calls', () async {
      store.latency = const Duration(seconds: 5);
      controller.onChanged('dracula');
      await pass(2100);
      controller.onChanged('draculas');
      await pass(400);
      expect(store.calls.single.cancelledWhilePending, isTrue);
      await pass(6000);
      expect(section().results, isEmpty);
    });

    test('2 letters ask only on Search', () async {
      controller.onChanged('It');
      await pass(10000);
      expect(library.calls.single.query, 'It');
      expect(asked(), isEmpty);
      expect(section().status, SourceStatus.idle);
      await submit('It');
      expect(asked(), ['It']);
    });
  });

  group('remembered results', () {
    test('the same search and an earlier one are shown again', () async {
      await submit('dracula');
      await submit('emma');
      await submit('dracula');
      await submit('dracula');
      expect(asked(), ['dracula', 'emma']);
      expect(section().results.single.itemId, 'dracula-1');
    });

    test('typing back shows them before the wait for plugins ends', () async {
      await submit('dracula');
      controller.onChanged('draculas');
      await pass(400);
      expect(section().status, SourceStatus.idle);
      controller.onChanged('dracula');
      await pass(400);
      expect(section().results.single.itemId, 'dracula-1');
      await pass(5000);
      expect(asked(), ['dracula']);
    });

    test('after 10 minutes the plugin is asked again', () async {
      await submit('dracula');
      clock.advance(const Duration(minutes: 10));
      await submit('dracula');
      expect(asked(), hasLength(2));
    });

    test('nothing found is an answer too', () async {
      answer = (_, _) => _page([]);
      await submit('zzz');
      await submit('emma');
      await submit('zzz');
      expect(asked(), ['zzz', 'emma']);
      expect(section().status, SourceStatus.empty);
    });

    test('a failure, a rate limit and a time-out are not kept', () async {
      for (final status in [
        SourceStatus.failed,
        SourceStatus.needsSignIn,
        SourceStatus.rateLimited,
      ]) {
        store.calls.clear();
        answer = (_, _) => PluginSearchRefusal(status, retryAfterSeconds: 5);
        await submit('query ${status.name}');
        expect(section().status, status);
        await pass(6000);
        await submit('query ${status.name}');
        expect(asked(), hasLength(2), reason: status.name);
        await pass(6000);
      }
      store
        ..calls.clear()
        ..latency = const Duration(seconds: 20);
      await submit('slow');
      await pass(15000);
      expect(section().status, SourceStatus.timedOut);
      await submit('slow');
      expect(asked(), hasLength(2));
      expect(
        memory.holds((query: 'slow', sourceId: 'store', revision: version)),
        isFalse,
      );
    });

    test('a cancelled answer is not kept', () async {
      store.latency = const Duration(seconds: 1);
      await submit('dracula');
      await submit('emma');
      await pass(2000);
      await submit('dracula');
      expect(asked(), ['dracula', 'emma', 'dracula']);
    });

    test(
      'only the failed source is asked when Search is pressed again',
      () async {
        answer = (_, _) => const PluginSearchRefusal(SourceStatus.failed);
        await submit('dracula');
        await submit('dracula');
        expect(asked(), hasLength(2));
        expect(other.calls, hasLength(1));
      },
    );

    test('Search pressed twice does not restart a running call', () async {
      store.latency = const Duration(seconds: 1);
      await submit('dracula');
      await submit('dracula');
      await pass(2000);
      expect(asked(), hasLength(1));
      expect(section().status, SourceStatus.results);
    });

    test('another version, account or setting asks again', () async {
      await submit('dracula');
      version = '1.1.0';
      await submit('dracula');
      expect(asked(), hasLength(2), reason: 'updated');
      memory.forgetPlugin('store');
      await submit('dracula');
      expect(asked(), hasLength(3), reason: 'signed in');
      expect(other.calls, hasLength(2), reason: 'the update only');
    });

    test('an answer from before a sign-in is not kept', () async {
      store.latency = const Duration(seconds: 1);
      await submit('dracula');
      memory.forgetPlugin('store');
      await pass(2000);
      expect(section().status, SourceStatus.results);
      await submit('dracula');
      expect(asked(), hasLength(2));
    });

    test('an update while a call runs starts it again', () async {
      store.latency = const Duration(seconds: 1);
      await submit('dracula');
      version = '1.1.0';
      await submit('dracula');
      expect(store.calls.first.cancelledWhilePending, isTrue);
      await pass(2000);
      expect(asked(), hasLength(2));
      expect(section().status, SourceStatus.results);
    });

    test('switching a source off and on asks nobody again', () async {
      await submit('dracula');
      otherIncluded = false;
      await submit('dracula');
      expect(coordinator.state.stateOf('other'), isNull);
      otherIncluded = true;
      await submit('dracula');
      expect(section('other').status, SourceStatus.results);
      expect(asked(), hasLength(1));
      expect(other.calls, hasLength(1));
    });

    test('library hints are worked out again', () async {
      await submit('dracula');
      expect(section().results.single.libraryMatch, isNull);
      books = [
        LibraryBook(
          id: 'b1',
          parentId: null,
          sortOrder: 0,
          title: 'Bought',
          addedAt: DateTime.utc(2026),
          sourceId: 'store',
          sourceUrl: pluginBookSourceUrl('store', 'dracula-1'),
        ),
      ];
      await submit('emma');
      await pass(6000);
      await submit('dracula');
      expect(section().results.single.libraryMatch, LibraryMatchKind.exact);
      books = [];
      await submit('emma');
      await pass(6000);
      await submit('dracula');
      expect(section().results.single.libraryMatch, isNull);
      expect(asked(), ['dracula', 'emma']);
    });

    test('are not shown offline, and come back without a call', () async {
      await submit('dracula');
      net.isOnline = false;
      await submit('dracula');
      expect(section().status, SourceStatus.offline);
      net.isOnline = true;
      await pass(100);
      expect(section().status, SourceStatus.results);
      expect(asked(), hasLength(1));
    });
  });

  group('back online while typing', () {
    test('plugins still wait for the pause', () async {
      net.isOnline = false;
      controller.onChanged('dracula');
      await pass(1000);
      expect(section().status, SourceStatus.offline);
      net.isOnline = true;
      await pass(100);
      expect(section().status, SourceStatus.idle);
      expect(asked(), isEmpty);
      await pass(1000);
      expect(asked(), ['dracula']);
    });
  });

  group('pages', () {
    setUp(() {
      answer = (query, page) => page == null
          ? _page(['1', '2'], nextPage: 'p2')
          : _page(['3'], nextPage: 'p3');
    });

    test('loaded so far come back, and Show more goes on', () async {
      await submit('dracula');
      coordinator.loadMore('store', generation: generation());
      await pass(100);
      await submit('emma');
      store.calls.clear();
      await submit('dracula');
      expect(section().results.map((r) => r.itemId), ['1', '2', '3']);
      expect(store.calls, isEmpty);
      coordinator.loadMore('store', generation: generation());
      await pass(100);
      expect(store.calls.single.page, 'p3');
    });

    test('a token that is too old starts over on Try again', () async {
      await submit('dracula');
      await submit('emma');
      await submit('dracula');
      store.calls.clear();
      final good = answer;
      answer = (q, page) => page == null
          ? _page(['new'], nextPage: 'fresh')
          : const PluginSearchRefusal(SourceStatus.failed);
      coordinator.loadMore('store', generation: generation());
      await pass(100);
      expect(section().pagingFailure, SourceStatus.failed);
      expect(section().results, hasLength(2));
      coordinator.loadMore('store', generation: generation());
      expect(section().results, hasLength(2), reason: 'kept while it loads');
      await pass(100);
      expect(store.calls.map((c) => c.page), ['p2', null]);
      expect(section().results.map((r) => r.itemId), ['new']);
      answer = good;
      coordinator.loadMore('store', generation: generation());
      await pass(100);
      expect(store.calls.last.page, 'fresh');
    });

    test(
      'a failed page is asked for again when the section is fresh',
      () async {
        await submit('dracula');
        answer = (_, _) => const PluginSearchRefusal(SourceStatus.failed);
        for (var i = 0; i < 2; i++) {
          coordinator.loadMore('store', generation: generation());
          await pass(100);
        }
        expect(store.calls.map((c) => c.page), [null, 'p2', 'p2']);
      },
    );
  });

  group('refresh', () {
    test('asks every plugin again and keeps the library in place', () async {
      await submit('dracula');
      states.clear();
      controller.refresh('dracula');
      await pass(100);
      expect(asked(), hasLength(2));
      expect(other.calls, hasLength(2));
      expect(states.map((s) => s.stateOf('library')!.status).toSet(), {
        SourceStatus.results,
      });
      await submit('dracula');
      expect(asked(), hasLength(2), reason: 'the fresh answer is remembered');
    });

    test('twice in a row asks once', () async {
      store.latency = const Duration(seconds: 1);
      await submit('dracula');
      await pass(2000);
      controller
        ..refresh('dracula')
        ..refresh('dracula');
      await pass(2000);
      expect(asked(), hasLength(2));
    });

    test('during the wait asks once', () async {
      controller.onChanged('dracula');
      await pass(500);
      controller.refresh('dracula');
      await pass(5000);
      expect(asked(), hasLength(1));
    });

    test('Try again always asks', () async {
      answer = (_, _) => const PluginSearchRefusal(SourceStatus.failed);
      await submit('dracula');
      for (var i = 0; i < 3; i++) {
        coordinator.retry('store', generation: generation());
        await pass(100);
      }
      expect(asked(), hasLength(4));
      expect(other.calls, hasLength(1));
    });
  });
}
