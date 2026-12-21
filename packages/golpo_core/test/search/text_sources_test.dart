// Task 1.15 of add-search-and-downloads: texts plugins as search sources,
// over a FAKE texts port (no plugin host, no network).
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:golpo_core/search/testing.dart';
import 'package:test/test.dart';

import '../support/fake_plugin_port.dart' show RecordingSearchLog;
import '../support/search_fakes.dart';

void main() {
  late FakeClock clock;
  late RecordingSearchLog log;
  late TextBackedSearcher texts;
  late TextSearchAnswer Function(String, String?) answer;
  const gutenberg = SearchSource.text(
    id: 'org.example.gutenberg',
    displayName: 'Project Gutenberg',
  );

  setUp(() {
    clock = FakeClock();
    log = RecordingSearchLog();
    answer = (_, _) => textPageOf([
      testTextItem(
        'g345',
        title: 'Dracula',
        formats: [TextFormat.epub, TextFormat.txt],
      ),
      testTextItem('g1', formats: [TextFormat.mobi]),
    ], nextPage: 'p2');
    texts = TextBackedSearcher(
      gutenberg,
      clock: clock,
      answer: (q, page) => answer(q, page),
      log: log,
    );
  });

  Future<Object> run(
    TextBackedSearcher s, [
    String query = 'dracula',
    String? page,
  ]) async {
    final future =
        (page == null
                ? s.search(query, CancelToken())
                : s.searchPage(query, page, CancelToken()))
            .then<Object>((r) => r, onError: (Object e) => e);
    await settle();
    clock.advance(Duration.zero);
    return future;
  }

  group('rows', () {
    test(
      'carry the Free text badge, the formats and no library link',
      () async {
        final results = await run(texts) as SourceResults;
        final row = results.items.first;
        expect(row.source, gutenberg);
        expect(row.itemId, 'g345');
        expect(row.badge, SearchBadge.freeText);
        expect(row.badge!.label, 'Free text');
        expect(row.formats, ['EPUB', 'TXT']);
        expect(row.libraryBookId, isNull);
        expect(row.isText, isTrue);
        expect(results.items.last.formats, ['MOBI']);
        expect(results.nextPage, 'p2');
      },
    );

    test('are read as title, author, source, free text and formats', () async {
      final results = await run(texts) as SourceResults;
      expect(
        results.items.first.spokenLabel,
        'Dracula, Author, Project Gutenberg, free text, EPUB and TXT',
      );
    });

    test('show no price: a text has none', () async {
      final results = await run(texts) as SourceResults;
      for (final r in results.items) {
        expect(
          [r.title, ...r.authors, ...r.formats, r.badge!.label].join(' '),
          isNot(matches(RegExp(r'[\$€£¥]|price', caseSensitive: false))),
        );
      }
    });

    test('are plain text: markup stays literal', () async {
      answer = (_, _) => textPageOf([testTextItem('m', title: '<b>Bold</b>')]);
      final results = await run(texts) as SourceResults;
      expect(results.items.single.title, '<b>Bold</b>');
    });
  });

  group('the call', () {
    test('goes to the plugin id with the query and the page token', () async {
      await run(texts);
      await run(texts, 'dracula', 'p2');
      expect(texts.pluginIds, [
        'org.example.gutenberg',
        'org.example.gutenberg',
      ]);
      expect(texts.calls.map((c) => c.page), [null, 'p2']);
    });

    test('a text section of a searching plugin calls the plugin id', () async {
      final both = TextBackedSearcher(
        SearchSource.text(
          id: SearchSource.textSourceIdOf('org.example.store'),
          pluginId: 'org.example.store',
          displayName: SearchStrings.textSection('Store'),
        ),
        clock: clock,
        answer: (_, _) => textPageOf([testTextItem('a')]),
      );
      await run(both);
      expect(both.pluginIds, ['org.example.store']);
      expect(both.source.id, 'org.example.store#texts');
      expect(both.source.displayName, 'Store texts');
    });

    test('keeps 50 distinct rows and logs the rest as counts', () async {
      answer = (_, _) =>
          textPageOf([for (var i = 0; i < 60; i++) testTextItem('t${i % 55}')]);
      final results = await run(texts) as SourceResults;
      expect(results.items, hasLength(50));
      expect(log.entries, isNotEmpty);
      expect(log.entries.every((e) => e.pluginId == gutenberg.id), isTrue);
    });
  });

  group('refusals', () {
    for (final status in [
      SourceStatus.failed,
      SourceStatus.needsSignIn,
      SourceStatus.offline,
      SourceStatus.timedOut,
      SourceStatus.invalidResponse,
    ]) {
      test(status.name, () async {
        answer = (_, _) => TextSearchRefusal(status);
        final outcome = await run(texts) as SearchSourceFailure;
        expect(outcome.status, status);
      });
    }

    test('an unreadable page is an invalid response', () async {
      answer = (_, _) => TextSearchPageAnswer(
        TextSearchPage(items: const []),
        droppedCount: 3,
      );
      expect(
        (await run(texts) as SearchSourceFailure).status,
        SourceStatus.invalidResponse,
      );
    });

    test('a rate limit holds the plugin back without calling it', () async {
      answer = (_, _) => const TextSearchRefusal(
        SourceStatus.rateLimited,
        retryAfterSeconds: 30,
      );
      final first = await run(texts) as SearchSourceFailure;
      expect(first.status, SourceStatus.rateLimited);
      expect(first.retryAfterSeconds, 30);
      final second = await run(texts) as SearchSourceFailure;
      expect(second.status, SourceStatus.rateLimited);
      expect(texts.calls, hasLength(1), reason: 'not called during back-off');
      clock.advance(const Duration(seconds: 31));
      answer = (_, _) => textPageOf([testTextItem('a')]);
      expect(await run(texts), isA<SourceResults>());
    });
  });

  group('in a search', () {
    late FakeSearchConnectivity net;
    late FakeSearcher library;
    late FakeSearcher store;
    late LibraryDatabase db;
    late SearchCoordinator coordinator;
    late SearchPreferences prefs;
    var generation = 0;

    setUp(() async {
      generation = 0;
      net = FakeSearchConnectivity();
      db = LibraryDatabase(NativeDatabase.memory());
      prefs = await SearchPreferences.load(DriftSettingsStore(db));
      library = FakeSearcher(SearchSource.library, clock: clock);
      store = FakeSearcher(
        const SearchSource.plugin(
          id: 'org.example.store',
          displayName: 'Fast Store',
        ),
        clock: clock,
      );
      coordinator = SearchCoordinator(
        clock: clock,
        connectivity: net,
        candidates: () => applyIncludePreferences([
          // The text source is listed BEFORE the store: order is by kind.
          SearchCandidate.plugin(
            texts,
            enabled: true,
            capabilities: const {PluginCapability.texts},
          ),
          SearchCandidate.library(library),
          SearchCandidate.plugin(
            store,
            enabled: true,
            capabilities: const {PluginCapability.search},
          ),
        ], prefs),
      );
    });

    tearDown(() async {
      coordinator.dispose();
      await net.dispose();
      await db.close();
    });

    QueryIssued issue(String text) =>
        QueryIssued(text, ++generation, CancelToken());

    Future<void> search() async {
      coordinator.search(issue('dracula'));
      await advanceGradually(clock, const Duration(seconds: 1));
    }

    test('is queried by default, after the audiobook sections', () async {
      await search();
      expect(texts.callsFor('dracula'), hasLength(1));
      expect(
        [for (final s in coordinator.state.sections) s.source.id],
        ['library', 'org.example.store', 'org.example.gutenberg'],
      );
      expect(
        coordinator.state.stateOf(gutenberg.id)!.status,
        SourceStatus.results,
      );
    });

    test('switched off, it is not queried and has no section', () async {
      await prefs.setIncluded('org.example.gutenberg', false);
      await search();
      expect(texts.calls, isEmpty);
      expect(coordinator.state.stateOf(gutenberg.id), isNull);
      expect(store.calls, hasLength(1));
    });

    test('a disabled plugin is not queried', () async {
      final off = SearchCandidate.plugin(
        texts,
        enabled: false,
        capabilities: const {PluginCapability.texts},
      );
      expect(off.isEligible, isFalse);
    });

    test('offline shows an offline section and makes no call', () async {
      net.isOnline = false;
      await search();
      expect(texts.calls, isEmpty);
      expect(
        coordinator.state.stateOf(gutenberg.id)!.status,
        SourceStatus.offline,
      );
    });

    test('the one switch of a plugin governs both its sections', () async {
      final dual = TextBackedSearcher(
        SearchSource.text(
          id: SearchSource.textSourceIdOf('org.example.store'),
          pluginId: 'org.example.store',
          displayName: 'Fast Store texts',
        ),
        clock: clock,
        answer: (_, _) => textPageOf([testTextItem('a')]),
      );
      List<SearchCandidate> all() => applyIncludePreferences([
        SearchCandidate.library(library),
        SearchCandidate.plugin(
          store,
          enabled: true,
          capabilities: const {PluginCapability.search, PluginCapability.texts},
        ),
        SearchCandidate.plugin(
          dual,
          enabled: true,
          capabilities: const {PluginCapability.search, PluginCapability.texts},
        ),
      ], prefs);
      expect(all().where((c) => c.isEligible), hasLength(3));
      await prefs.setIncluded('org.example.store', false);
      expect(all().where((c) => c.isEligible), hasLength(1));
    });

    test(
      'pages with the plugin token, apart from the other sections',
      () async {
        await search();
        expect(
          coordinator.loadMore(gutenberg.id, generation: generation),
          isTrue,
        );
        await advanceGradually(clock, const Duration(seconds: 1));
        expect(texts.calls.map((c) => c.page), [null, 'p2']);
        expect(store.calls, hasLength(1));
      },
    );
  });
}
