/// Step definitions for the `unified-search` domain features. A step that
/// still throws waits for the task named by its scenario's `@wip` tag.
library;

import 'dart:async';
import 'dart:math';

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:test/test.dart';

import '../support/fake_plugin_port.dart';
import '../support/search_fakes.dart';
import '../support/text_download_world.dart'
    show TextDownloadWorld, textDownloadWorldKey;
import 'library_storage_steps.dart' show deviceOfflineKey;
import 'registry.dart';

const _worldKey = 'unified-search.query-world';
const _pastedKey = 'unified-search.pasted';
const _typedKey = 'unified-search.typed';

/// The query controller feeding a real [SearchCoordinator] over fake sources
/// built from `test/fixtures/fake_plugins`, all on one fake clock. The library
/// is always a source (a fake over the books the scenario adds); the real
/// library and plugin adapters are later tasks.
final class _QueryWorld {
  _QueryWorld(ScenarioContext ctx) {
    connectivity = _StepConnectivity(ctx);
    library = FakeSearcher(
      SearchSource.library,
      clock: clock,
      sequence: sequence,
      items: (self, query) => [
        for (final book in books)
          if (normalizeTitle(book.title).contains(normalizeTitle(query)) ||
              normalizeTitle(book.author ?? '').contains(normalizeTitle(query)))
            SearchResultVm.fromLibraryBook(book),
      ],
    );
    candidates.add(SearchCandidate.library(library));
    coordinator = SearchCoordinator(
      clock: clock,
      connectivity: connectivity,
      candidates: () => preferences == null
          ? candidates
          : applyIncludePreferences(candidates, preferences!),
      memory: memory,
    );
    coordinator.states.listen(states.add);
    controller = QueryController(
      clock: clock,
      listener: (e) {
        events.add(e);
        coordinator.onQueryEvent(e);
      },
    );
  }

  static final Map<String, Map<String, Object?>> fixtures =
      loadFakePluginFixtures();

  final FakeClock clock = FakeClock();

  /// The answers the coordinator shows again.
  late final SearchMemory memory = SearchMemory(clock: clock);

  /// The device's connectivity; online until a scenario says otherwise.
  late final _StepConnectivity connectivity;

  /// The device's database (in memory); "restarting the app" reopens the
  /// stores on it, so what survives is what was really written.
  final LibraryDatabase db = LibraryDatabase(NativeDatabase.memory());

  /// The recent searches, on [db].
  late SearchHistoryStore history = _openHistory();

  /// The include-in-search choices; null until a scenario needs them.
  SearchPreferences? preferences;

  SearchHistoryStore _openHistory() => DriftSearchHistoryStore(
    db,
    settings: DriftSettingsStore(db),
    clock: clock,
  );

  /// Loads the preferences on first use.
  Future<SearchPreferences> prefs() async =>
      preferences ??= await SearchPreferences.load(DriftSettingsStore(db));

  /// The app restarts: every store is opened afresh on the same database.
  Future<void> restart() async {
    history = _openHistory();
    preferences = await SearchPreferences.load(DriftSettingsStore(db));
  }

  final FakeSequence sequence = FakeSequence();
  final List<QueryEvent> events = [];
  final List<SearchCandidate> candidates = [];
  final List<LibraryBook> books = [];

  /// One library snapshot per query, shared by the hinted plugin sections.
  late final LibraryIndexSnapshots snapshots = LibraryIndexSnapshots(
    clock: clock,
    loadBooks: () async => List.of(books),
  );

  /// Adds a library book (ids `book-N`, in the order added).
  void addBook(String title, {String? author, String? plugin, String? item}) {
    books.add(
      LibraryBook(
        id: 'book-${books.length}',
        parentId: null,
        sortOrder: books.length,
        title: title,
        addedAt: DateTime.utc(2026),
        author: author,
        sourceId: plugin == null ? null : pluginIdOf(plugin),
        sourceUrl: plugin == null
            ? null
            : pluginBookSourceUrl(pluginIdOf(plugin), item!),
      ),
    );
  }

  static String pluginIdOf(String name) =>
      name.toLowerCase().replaceAll(' ', '-');

  /// Adds the plugin [name] answering [rows] (id, title, author) through the
  /// real duplicate-hinting adapter over the shared library snapshot.
  void addHintedPlugin(String name, List<(String, String, String)> rows) {
    final source = SearchSource.plugin(id: pluginIdOf(name), displayName: name);
    final fake = FakeSearcher(
      source,
      clock: clock,
      sequence: sequence,
      items: (self, query) => [
        for (final (id, title, author) in rows)
          SearchResultVm(
            source: source,
            itemId: id,
            title: title,
            authors: [author],
            badge: SearchBadge.credit(1),
          ),
      ],
    );
    plugins[name] = fake;
    candidates.add(
      SearchCandidate.plugin(
        DuplicateHintingSearcher(fake, snapshots),
        enabled: true,
        capabilities: const {PluginCapability.search},
      ),
    );
  }

  /// Lets every section finish (at most the source deadline each).
  Future<void> allFinished() async {
    for (final name in [SearchStrings.libraryName, ...plugins.keys]) {
      await finished(name);
    }
  }

  /// The row with [itemId] in any section of the current state.
  SearchResultVm rowOf(String itemId) =>
      [for (final section in state.sections) ...section.state.results]
          .singleWhere((r) => r.itemId == itemId);
  final Map<String, FakeSearcher> plugins = {};
  final List<SearchState> states = [];
  late final FakeSearcher library;
  late final SearchCoordinator coordinator;
  late final QueryController controller;

  /// The section last tapped, and its rows before the tap (for the paging
  /// steps).
  String? tappedSection;
  List<String> rowsBeforeTap = const [];

  /// The format filter the Link a text screen has selected.
  TextFormatFilter formatFilter = TextFormatFilter.all;

  /// What each text plugin answers when a scenario scripts it: (id, title,
  /// format, size) rows; the fixture's text otherwise.
  final Map<String, List<(String, String, TextFormat, int?)>> scriptedTexts =
      {};

  /// The text sections of the state, filtered as the screen has them.
  TextSearchView get textView => TextSearchView.of(state, filter: formatFilter);

  /// Adds the enabled texts plugin [name] (its fixture, else the
  /// Project Gutenberg one) answering one free text through the real
  /// [TextSearchSource] over a scripted [TextSearchPort].
  TextBackedSearcher addTextPlugin(String name) {
    final json = fixtures[name] ?? fixtures['Project Gutenberg']!;
    final fixture = FakeSearcher.fromFixture(
      json,
      clock: clock,
      sequence: sequence,
      name: name,
    );
    final texts =
        (((json['fake'] as Map?)?['search'] as Map?)?['textResults']
            as List?) ??
        const [];
    final fake = TextBackedSearcher(
      fixture.source,
      clock: clock,
      sequence: sequence,
      latency: fixture.latency,
      answer: (query, page) => scriptedTexts[name] != null
          ? textPageOf([
              for (final (id, title, format, size) in scriptedTexts[name]!)
                TextItem(
                  id: id,
                  title: title,
                  authors: const ['Bram Stoker'],
                  formats: [TextFormatOffer(format: format, sizeBytes: size)],
                ),
            ])
          : textPageOf([
              for (final t in texts.cast<Map<String, Object?>>())
                TextItem(
                  id: t['id']! as String,
                  title: t['title']! as String,
                  authors: (t['authors']! as List).cast<String>(),
                  formats: const [
                    TextFormatOffer(format: TextFormat.epub),
                    TextFormatOffer(format: TextFormat.txt),
                  ],
                ),
            ]),
      log: searchLog,
    );
    plugins[name] = fake;
    candidates.add(
      SearchCandidate.plugin(
        fake,
        enabled: true,
        capabilities: const {PluginCapability.texts},
      ),
    );
    return fake;
  }

  /// The plugin the last "receives the query" step named.
  String? queriedPlugin;

  /// Lets time pass until the section of [name] is no longer loading more.
  Future<SourceState> pageLoaded(String name) async {
    for (
      var waited = Duration.zero;
      sectionOf(name).loadingMore && waited < searchSourceDeadline;
      waited += const Duration(milliseconds: 100)
    ) {
      await pass(const Duration(milliseconds: 100));
    }
    return sectionOf(name);
  }

  /// Adds a paged plugin: page `pK` has [size] items, the token after it is
  /// `p(K+1)` until page [pages]; [rejectPage] (a page number) answers with
  /// the refusal for that error code instead.
  PluginBackedSearcher addPagedPlugin(
    String name, {
    required int pages,
    required int size,
    int? rejectPage,
    String? rejectCode,
  }) {
    final id = pluginIdOf(name);
    PluginSearchAnswer answer(String query, String? token) {
      final number = token == null ? 1 : int.parse(token.substring(1));
      if (number == rejectPage) {
        return refusalForError({'code': rejectCode});
      }
      return PluginSearchPageAnswer(
        PluginSearchPage(
          items: [for (var i = 0; i < size; i++) testItem('$id-$number-$i')],
          nextPage: number < pages ? 'p${number + 1}' : null,
        ),
      );
    }

    return addPortPlugin(
      name,
      (query) => answer(query, null),
      answerPage: answer,
    );
  }

  /// Call counts per source before the last retry.
  Map<FakeSearcher, int> callsBeforeRetry = {};

  List<QueryIssued> get issued => events.whereType<QueryIssued>().toList();

  SearchState get state => coordinator.state;

  void advance(int ms) => clock.advance(Duration(milliseconds: ms));

  Future<void> pass(Duration by) => advanceGradually(clock, by);

  /// Adds the plugin [name] from its fixture (or the Fast Store fixture under
  /// that name when no fixture has it), with the scenario's overrides.
  FakeSearcher addPlugin(
    String name, {
    bool enabled = true,
    Duration? latency,
    FakeBehaviour? behaviour,
    SearchSourceFailure? failure,
    Set<PluginCapability>? capabilities,
  }) {
    final json = fixtures[name] ?? fixtures['Fast Store']!;
    final fake = FakeSearcher.fromFixture(
      json,
      clock: clock,
      sequence: sequence,
      name: name,
      latency: latency,
      behaviour: behaviour,
      failure: failure,
    );
    plugins[name] = fake;
    candidates.add(
      SearchCandidate.plugin(
        fake,
        enabled: enabled,
        capabilities:
            capabilities ??
            {
              for (final c in (json['capabilities']! as List).cast<String>())
                ?PluginCapability.fromWireName(c),
            },
      ),
    );
    return fake;
  }

  /// What the plugin sources wrote to their plugin logs.
  final RecordingSearchLog searchLog = RecordingSearchLog();

  /// Adds the plugin [name] whose answers go through the real
  /// [PluginSearchSource] over a scripted port; [answer] is what the plugin
  /// host adapter would hand the source for a query.
  PluginBackedSearcher addPortPlugin(
    String name,
    PluginSearchAnswer Function(String query) answer, {
    PluginSearchAnswer Function(String query, String? page)? answerPage,
  }) {
    final json = fixtures[name] ?? fixtures['Fast Store']!;
    final fixture = FakeSearcher.fromFixture(
      json,
      clock: clock,
      sequence: sequence,
      name: name,
    );
    final fake = PluginBackedSearcher(
      fixture.source,
      clock: clock,
      sequence: sequence,
      latency: fixture.latency,
      answer: answer,
      answerPage: answerPage,
      log: searchLog,
    );
    plugins[name] = fake;
    candidates.add(
      SearchCandidate.plugin(
        fake,
        enabled: true,
        capabilities: const {PluginCapability.search},
      ),
    );
    return fake;
  }

  /// Lets time pass until the section of [name] is no longer searching (at
  /// most the source deadline) and returns its state.
  Future<SourceState> finished(String name) async {
    for (
      var waited = Duration.zero;
      sectionOf(name).status == SourceStatus.searching &&
          waited < searchSourceDeadline;
      waited += const Duration(milliseconds: 100)
    ) {
      await pass(const Duration(milliseconds: 100));
    }
    return sectionOf(name);
  }

  /// The source of the section named [name] ("In your library" or a plugin).
  FakeSearcher source(String name) =>
      name == SearchStrings.libraryName ? library : plugins[name]!;

  SourceState sectionOf(String name) =>
      state.stateOf(source(name).source.id) ??
      fail('no section for "$name" in $state');

  Iterable<FakeSearcher> get allSources => [library, ...plugins.values];
}

_QueryWorld _world(ScenarioContext ctx) =>
    (ctx[_worldKey] as _QueryWorld?) ?? (ctx[_worldKey] = _QueryWorld(ctx));

/// Offline once the shared `the device is offline` step ran (it sets
/// [deviceOfflineKey]), checked at every read so the order of steps is free.
final class _StepConnectivity implements SearchConnectivity {
  _StepConnectivity(this.ctx);
  final ScenarioContext ctx;
  final _changes = StreamController<bool>.broadcast(sync: true);

  @override
  bool get isOnline => ctx.state[deviceOfflineKey] != true;

  @override
  Stream<bool> get changes => _changes.stream;

  /// Publishes that connectivity returned.
  void announceOnline() => _changes.add(true);
}

/// One item a fake plugin offers: the availability is the scenario's wording,
/// `owned`, `free`, `credits N` or `price`.
final class _Offer {
  const _Offer(
    this.title,
    this.author,
    this.availability, {
    this.tags = const [],
  });
  final String title;
  final String author;
  final String availability;
  final List<String> tags;
}

/// "M4B, MP3" as a list; an empty text is no tag.
List<String> _tagList(Object? text) => [
  for (final t in (text! as String).split(', '))
    if (t.isNotEmpty) t,
];

const _waitedKey = 'unified-search.waited';
const _rowsKey = 'unified-search.rows';
const _offeredKey = 'unified-search.offered';

List<SearchResultVm> _rows(ScenarioContext ctx) =>
    (ctx[_rowsKey] as List<SearchResultVm>?) ?? const [];

List<String> _offeredTitles(ScenarioContext ctx) =>
    (ctx[_offeredKey] as List<String>?) ?? const [];

Object _availabilityJson(String wording) {
  if (wording == 'owned' || wording == 'free') return wording;
  if (wording == 'price') {
    return {
      'price': {'amount': 9.99, 'currency': 'USD'},
    };
  }
  final credits = RegExp(r'^credits (\d+)$').firstMatch(wording);
  if (credits != null) return {'credits': int.parse(credits.group(1)!)};
  throw ArgumentError('Unknown availability wording: $wording');
}

/// Runs the plugin's items through the host's real result validator (which
/// drops price availabilities) and builds the rows the screen would show.
void _offerItems(ScenarioContext ctx, String plugin, List<_Offer> offers) {
  final page = validateSearchResult({
    'items': [
      for (var i = 0; i < offers.length; i++)
        {
          'id': 'item-$i',
          'title': offers[i].title,
          'authors': [offers[i].author],
          'availability': _availabilityJson(offers[i].availability),
          'tags': offers[i].tags,
        },
    ],
  }, ContractContext(allowlist: DomainAllowlist.none, itemTagsAllowed: true));
  final accepted = page as ContractAccepted<PluginSearchPage>;
  final source = SearchSource.plugin(
    id: plugin.toLowerCase().replaceAll(' ', '-'),
    displayName: plugin,
  );
  ctx[_offeredKey] = [..._offeredTitles(ctx), for (final o in offers) o.title];
  ctx[_rowsKey] = [
    ..._rows(ctx),
    for (final item in accepted.value.items)
      SearchResultVm.fromPluginItem(source, item),
  ];
}

/// How often a plugin (0) received a query (1).
Future<void> _askedFor(ScenarioContext ctx, List<Object?> args) async {
  final plugin = _world(ctx).source(args[0]! as String);
  await settle();
  expect(plugin.callsFor(args[1]! as String), hasLength(args[2]! as int));
}

/// Registers the steps of `features/unified-search` tagged `@domain`.
void registerUnifiedSearchSteps(StepRegistry registry) {
  registry
    ..define('a disabled search plugin {string}', (ctx, args) {
      _world(ctx).addPlugin(args[0]! as String, enabled: false);
    })
    ..define(
      'a fresh install with the search plugin {string} and the texts plugin {string}',
      (ctx, args) {
        _world(ctx)
          ..addPlugin(args[0]! as String)
          ..addTextPlugin(args[1]! as String);
      },
    )
    ..define('all three calls start before any of them finishes', (
      ctx,
      args,
    ) async {
      final w = _world(ctx);
      await w.pass(searchSourceDeadline);
      final calls = [for (final f in w.allSources) ...f.calls];
      expect(calls, hasLength(3));
      expect(calls.every((c) => c.finished), isTrue);
      final lastStart = calls.map((c) => c.startSeq).reduce(max);
      final firstFinish = calls.map((c) => c.finishSeq!).reduce(min);
      expect(lastStart, lessThan(firstFinish));
    })
    ..define(
      'an enabled plugin {string} that declares only the account capability',
      (ctx, args) {
        _world(ctx).addPlugin(
          args[0]! as String,
          capabilities: const {PluginCapability.account},
        );
      },
    )
    ..define('connectivity returns', (ctx, args) async {
      ctx.state[deviceOfflineKey] = false;
      final download = ctx.state[textDownloadWorldKey];
      if (download is TextDownloadWorld) {
        download.rig.connectivity.kind = NetworkKind.wifi;
        await download.rig.settle();
        return;
      }
      _world(ctx).connectivity.announceOnline();
      await settle();
    })
    ..define(
      'the library is queried once for {string} {int} ms after the last keystroke',
      (ctx, args) {
        final w = _world(ctx);
        final wait = args[1]! as int;
        w.advance(wait - 1);
        expect(w.library.calls, isEmpty, reason: 'not before $wait ms');
        w.advance(1);
        ctx[_waitedKey] = wait;
        expect(w.library.calls.map((c) => c.query), [args[0]]);
      },
    )
    ..define(
      'each plugin is queried once for {string} {int} ms after the last keystroke',
      (ctx, args) {
        final w = _world(ctx);
        final wait = args[1]! as int;
        w.advance(wait - (ctx[_waitedKey]! as int) - 1);
        for (final p in w.plugins.values) {
          expect(p.calls, isEmpty, reason: 'not before $wait ms');
        }
        w.advance(1);
        expect(w.library.calls, hasLength(1));
        for (final p in w.plugins.values) {
          expect(p.calls.map((c) => c.query), [args[0]]);
        }
      },
    )
    ..define('the plugin {string} was asked for {string} {int} time', _askedFor)
    ..define(
      'the plugin {string} was asked for {string} {int} times',
      _askedFor,
    )
    ..define(
      'the user types {string}, pauses for {int} ms and types {string}',
      (ctx, args) async {
        final w = _world(ctx);
        w.controller.onChanged(args[0]! as String);
        await w.pass(Duration(milliseconds: args[1]! as int));
        w.controller.onChanged(args[2]! as String);
      },
    )
    ..define('the user types {string} and stops for {int} seconds', (
      ctx,
      args,
    ) async {
      final w = _world(ctx);
      w.controller.onChanged(args[0]! as String);
      await w.pass(Duration(seconds: args[1]! as int));
    })
    ..define('the user searched {string} and the results arrived', (
      ctx,
      args,
    ) async {
      final w = _world(ctx);
      w.controller.submit(args[0]! as String);
      await w.allFinished();
    })
    ..define('{int} minutes pass and the user searches {string}', (
      ctx,
      args,
    ) async {
      final w = _world(ctx);
      w.clock.advance(Duration(minutes: args[0]! as int));
      w.controller.submit(args[1]! as String);
      await w.allFinished();
    })
    ..define('{string} is updated and the user searches {string}', (
      ctx,
      args,
    ) async {
      final w = _world(ctx);
      final id = w.source(args[0]! as String).source.id;
      final at = w.candidates.indexWhere((c) => c.searcher.source.id == id);
      final old = w.candidates[at];
      w.candidates[at] = SearchCandidate.plugin(
        old.searcher,
        enabled: old.enabled,
        capabilities: old.capabilities,
        revision: '2.0.0',
      );
      w.controller.submit(args[1]! as String);
      await w.allFinished();
    })
    ..define('the account of {string} changes and the user searches {string}', (
      ctx,
      args,
    ) async {
      final w = _world(ctx);
      w.memory.forgetPlugin(w.source(args[0]! as String).source.pluginId);
      w.controller.submit(args[1]! as String);
      await w.allFinished();
    })
    ..define('the user switches {string} off and on and searches {string}', (
      ctx,
      args,
    ) async {
      final w = _world(ctx);
      final id = w.source(args[0]! as String).source.pluginId;
      final prefs = await w.prefs();
      await prefs.setIncluded(id, false);
      w.controller.submit(args[1]! as String);
      await settle();
      expect(w.state.stateOf(id), isNull);
      await prefs.setIncluded(id, true);
      w.controller.submit(args[1]! as String);
      await w.allFinished();
    })
    ..define('the user refreshes the results of {string}', (ctx, args) async {
      final w = _world(ctx);
      w.controller.refresh(args[0]! as String);
      await w.allFinished();
    })
    ..define('the user loaded the next page of {string}', (ctx, args) async {
      final w = _world(ctx);
      final name = args[0]! as String;
      await w.finished(name);
      expect(
        w.coordinator.loadMore(
          w.source(name).source.id,
          generation: w.state.generation,
        ),
        isTrue,
      );
      await w.pageLoaded(name);
    })
    ..define(
      'the page fails and the user taps {string} in the section of {string}',
      (ctx, args) async {
        final w = _world(ctx);
        final name = args[1]! as String;
        final failed = await w.pageLoaded(name);
        expect(sectionFooterAction(failed), args[0]);
        w.coordinator.loadMore(
          w.source(name).source.id,
          generation: w.state.generation,
        );
        await w.pageLoaded(name);
      },
    )
    ..define('the last call of {string} asks for the first page of {string}', (
      ctx,
      args,
    ) {
      final w = _world(ctx);
      final name = args[0]! as String;
      final call = w.source(name).calls.last;
      expect((call.query, call.page), (args[1], null));
      expect(w.sectionOf(name).pagingFailure, isNull);
    })
    ..define('the section of {string} holds {int} results', (ctx, args) async {
      final section = await _world(ctx).finished(args[0]! as String);
      expect(section.results, hasLength(args[1]! as int));
    })
    ..define('every source is queried immediately', (ctx, args) {
      expect(_world(ctx).issued.single.asksPlugins, isTrue);
    })
    ..define('every source receives the text {string}', (ctx, args) {
      expect(_world(ctx).issued.map((e) => e.text), [args[0]]);
    })
    ..define('its footer shows {string} with the action {string}', (
      ctx,
      args,
    ) async {
      final w = _world(ctx);
      final section = await w.pageLoaded(w.tappedSection!);
      expect(sectionFooterMessage(section), args[0]);
      expect(sectionFooterAction(section), args[1]);
      expect(sectionFooterActionEnabled(section), isTrue);
    })
    ..define('its section comes after the section of {string}', (ctx, args) {
      final w = _world(ctx);
      final ids = [for (final s in w.state.sections) s.source.id];
      final mine = ids.indexOf(w.source(w.queriedPlugin!).source.id);
      final other = ids.indexOf(w.source(args[0]! as String).source.id);
      expect(other, isNonNegative, reason: 'no section of ${args[0]}');
      expect(mine, greaterThan(other), reason: '$ids');
    })
    ..define('its section holds results with the badge {string}', (
      ctx,
      args,
    ) async {
      final w = _world(ctx);
      final section = await w.finished(w.queriedPlugin!);
      expect(section.status, SourceStatus.results);
      expect(section.results, isNotEmpty);
      for (final row in section.results) {
        expect(row.badge?.label, args[0]);
      }
    })
    ..define('no plugin receives a search call', (ctx, args) async {
      final w = _world(ctx);
      await w.pass(searchSourceDeadline);
      for (final plugin in w.plugins.values) {
        expect(plugin.calls, isEmpty, reason: plugin.source.id);
      }
    })
    ..define('no price text appears in any row', (ctx, args) {
      final currency = RegExp(
        r'[\$€£¥]|\d\s?(usd|eur|gbp|dollars?|euros?|pounds?)|price',
        caseSensitive: false,
      );
      for (final r in _rows(ctx)) {
        final text = [
          r.title,
          ...r.authors,
          ...r.narrators,
          r.source.displayName,
          r.badge?.label ?? '',
          r.spokenLabel,
        ].join(' ');
        expect(text, isNot(matches(currency)));
      }
    })
    ..define('no result of the query {string} is shown', (ctx, args) {
      final w = _world(ctx);
      final query = args[0]! as String;
      expect(
        [for (final f in w.plugins.values) ...f.callsFor(query)]
            .any((c) => c.finished),
        isTrue,
        reason: 'a source did answer "$query"',
      );
      for (final state in w.states) {
        for (final r in state.sections.expand((x) => x.state.results)) {
          if (queryOfResult[r] == query) expect(state.query, query);
        }
      }
      expect(w.state.query, isNot(query));
    })
    ..define('no second query is issued when {int} ms have passed', (
      ctx,
      args,
    ) {
      final w = _world(ctx)..advance(args[0]! as int);
      expect(w.issued, hasLength(1));
    })
    ..define('no source is queried', (ctx, args) {
      expect(_world(ctx).issued, isEmpty);
    })
    ..define('only library results are shown', (ctx, args) async {
      final w = _world(ctx);
      await w.allFinished();
      for (final section in w.state.sections) {
        if (section.source.kind == SearchSourceKind.library) {
          expect(section.state.status, SourceStatus.results);
        } else {
          expect(section.state.results, isEmpty);
          expect(section.state.status, SourceStatus.offline);
        }
      }
    })
    ..define('only the plugin {string} is queried again', (ctx, args) {
      final w = _world(ctx);
      final again = w.source(args[0]! as String);
      for (final f in w.allSources) {
        expect(
          f.calls.length,
          w.callsBeforeRetry[f]! + (f == again ? 1 : 0),
          reason: f.source.displayName,
        );
      }
    })
    ..define(
      'plugin results with the availabilities {string}, {string} and {string}',
      (ctx, args) => _offerItems(ctx, 'Mock Store', [
        for (final a in args) _Offer('Dracula', 'Bram Stoker', a! as String),
      ]),
    )
    ..define('tapping the row of {string} opens the library book {string}', (
      ctx,
      args,
    ) async {
      await _world(ctx).allFinished();
      final w = _world(ctx);
      final target = w.rowOf(args[0]! as String).libraryBookId;
      expect(target, isNotNull);
      expect(w.books.singleWhere((b) => b.id == target).title, args[1]);
    })
    ..define(
      'tapping the row of {string} opens the plugin detail of {string}',
      (ctx, args) async {
        await _world(ctx).allFinished();
        final row = _world(ctx).rowOf(args[0]! as String);
        expect(row.libraryBookId, isNull);
        expect(row.source.kind, SearchSourceKind.plugin);
        expect(row.itemId, args[1]);
      },
    )
    ..define('the app restarts for search', (ctx, args) async {
      await _world(ctx).restart();
    })
    ..define('the badge of {string} in {string} reads {string}', (
      ctx,
      args,
    ) async {
      await _world(ctx).allFinished();
      final w = _world(ctx);
      final rows = w.sectionOf(args[1]! as String).results;
      expect(rows.singleWhere((r) => r.title == args[0]).badge?.label, args[2]);
    })
    ..define(
      'the badges read {string}, {string} and {string}',
      (ctx, args) => expect(
        [for (final r in _rows(ctx)) r.badge?.label],
        [for (final a in args) a! as String],
      ),
    )
    ..define('the item {string} has no badge', (ctx, args) {
      final row = _rows(ctx).singleWhere((r) => r.title == args[0]);
      expect(row.badge, isNull);
    })
    ..define('the enabled search plugin {string}', (ctx, args) {
      _world(ctx).addPlugin(args[0]! as String);
    })
    ..define('the enabled search plugin {string} that answers after {int} ms', (
      ctx,
      args,
    ) {
      _world(ctx).addPlugin(
        args[0]! as String,
        latency: Duration(milliseconds: args[1]! as int),
      );
    })
    ..define(
      'the enabled search plugin {string} that answers after {int} seconds',
      (ctx, args) {
        _world(ctx).addPlugin(
          args[0]! as String,
          latency: Duration(seconds: args[1]! as int),
        );
      },
    )
    ..define(
      'the enabled search plugin {string} that is rate limited for {int} seconds',
      (ctx, args) {
        final seconds = args[1]! as int;
        _world(ctx).addPortPlugin(
          args[0]! as String,
          (query) => refusalForError({
            'code': 'rate-limited',
            'retryAfterSeconds': seconds,
          }),
        );
      },
    )
    ..define('the enabled search plugin {string} that never answers', (
      ctx,
      args,
    ) {
      _world(ctx).addPlugin(args[0]! as String, behaviour: FakeBehaviour.never);
    })
    ..define('the enabled search plugin {string} that rejects with {string}', (
      ctx,
      args,
    ) {
      _world(ctx).addPortPlugin(
        args[0]! as String,
        (query) => refusalForError({'code': args[1]}),
      );
    })
    ..define(
      'the enabled search plugin {string} that rejects with {string} and the reason {string}',
      (ctx, args) {
        _world(ctx).addPortPlugin(
          args[0]! as String,
          (query) => refusalForError({'code': args[1], 'reason': args[2]}),
        );
      },
    )
    ..define(
      'the enabled search plugin {string} that returns two items with the id {string}',
      (ctx, args) {
        final id = args[1]! as String;
        _world(ctx).addPortPlugin(
          args[0]! as String,
          (query) => pageOf([
            testItem(id, title: 'First'),
            testItem(id, title: 'Second'),
          ]),
        );
      },
    )
    ..define(
      'the enabled search plugin {string} that returns {int} items in one page',
      (ctx, args) {
        final count = args[1]! as int;
        _world(ctx).addPortPlugin(
          args[0]! as String,
          (query) =>
              pageOf([for (var i = 0; i < count; i++) testItem('item-$i')]),
        );
      },
    )
    ..define(
      'the enabled search plugin {string} whose every item fails validation',
      (ctx, args) {
        // The host's real validator drops every one of these.
        final validated = validateSearchResult({
          'items': [
            {'id': '', 'title': 5},
            {'id': 'x', 'authors': 'nobody'},
            'not an object',
          ],
        }, ContractContext(allowlist: DomainAllowlist.none));
        final accepted = validated as ContractAccepted<PluginSearchPage>;
        final answer = PluginSearchPageAnswer(
          accepted.value,
          droppedCount: accepted.issueCount,
        );
        _world(ctx).addPortPlugin(args[0]! as String, (query) => answer);
      },
    )
    ..define(
      'the enabled search plugin {string} whose page {int} rejects with {string}',
      (ctx, args) {
        _world(ctx).addPagedPlugin(
          args[0]! as String,
          pages: 3,
          size: 20,
          rejectPage: args[1]! as int,
          rejectCode: args[2]! as String,
        );
      },
    )
    ..define(
      'the enabled search plugin {string} with {int} pages of {int} items',
      (ctx, args) {
        _world(ctx).addPagedPlugin(
          args[0]! as String,
          pages: args[1]! as int,
          size: args[2]! as int,
        );
      },
    )
    ..define('the enabled search plugins {string} and {string}', (ctx, args) {
      _world(ctx)
        ..addPlugin(args[0]! as String)
        ..addPlugin(args[1]! as String);
    })
    ..define('the enabled texts plugins {string} and {string} in that order', (
      ctx,
      args,
    ) {
      _world(ctx)
        ..addTextPlugin(args[0]! as String)
        ..addTextPlugin(args[1]! as String);
    })
    ..define(
      'the Link a text search for {string} is answered by both plugins',
      (ctx, args) async {
        final w = _world(ctx);
        w.controller.submit(args[0]! as String);
        await settle();
        await w.allFinished();
      },
    )
    ..define(
      'the Link a text search for {string} is answered with results in the formats {string} and {string}',
      (ctx, args) async {
        final w = _world(ctx);
        final formats = [
          for (final i in [1, 2])
            TextFormat.fromWireName((args[i]! as String).toLowerCase())!,
        ];
        // The plugin's answer: one text per format, sizes known for EPUB.
        w.scriptedTexts[w.plugins.keys.single] = [
          for (var i = 0; i < formats.length; i++)
            (
              'text-$i',
              'Dracula ${formats[i].wireName}',
              formats[i],
              formats[i] == TextFormat.epub ? 1100000 : 800000,
            ),
        ];
        w.controller.submit(args[0]! as String);
        await settle();
        await w.allFinished();
      },
    )
    ..define('the user selects the format filter {string}', (ctx, args) {
      _world(ctx).formatFilter = TextFormatFilter.values.byName(
        (args[0]! as String).toLowerCase(),
      );
    })
    ..define('only results offering {string} remain', (ctx, args) {
      final format = TextFormat.fromWireName(
        (args[0]! as String).toLowerCase(),
      );
      final rows = [for (final s in _world(ctx).textView.sections) ...s.rows];
      expect(rows, isNotEmpty);
      for (final r in rows) {
        expect(r.result.formatOffers.map((o) => o.format), contains(format));
      }
      expect(
        rows.map((r) => r.result.formatOffers.map((o) => o.format).toList()),
        everyElement(contains(format)),
      );
      expect(rows, hasLength(1), reason: 'the other format was filtered out');
    })
    ..define('each remaining result shows its {string} size when known', (
      ctx,
      args,
    ) {
      final format = TextFormat.fromWireName(
        (args[0]! as String).toLowerCase(),
      );
      for (final s in _world(ctx).textView.sections) {
        for (final r in s.rows) {
          expect(r.offer.format, format);
          expect(r.offer.sizeBytes, isNotNull);
          expect(r.offer.sizeBytes, 1100000);
        }
      }
    })
    ..define(
      'the results are in {int} sections named {string} and {string} in plugin management order',
      (ctx, args) {
        final sections = _world(ctx).textView.sections;
        expect(sections, hasLength(args[0]! as int));
        expect(sections.map((s) => s.source.displayName), [args[1], args[2]]);
        for (final s in sections) {
          expect(s.state.status, SourceStatus.results);
        }
      },
    )
    ..define(
      'the search state has the section {string} with results badged {string}',
      (ctx, args) async {
        final w = _world(ctx);
        final section = await w.finished(args[0]! as String);
        expect(section.status, SourceStatus.results);
        for (final r in section.results) {
          expect(r.badge?.label, args[1]);
        }
      },
    )
    ..define('the section {string} comes after the section of {string}', (
      ctx,
      args,
    ) {
      final w = _world(ctx);
      final ids = [for (final s in w.state.sections) s.source.id];
      final mine = ids.indexOf(w.source(args[0]! as String).source.id);
      final other = ids.indexOf(w.source(args[1]! as String).source.id);
      expect(other, isNonNegative, reason: 'no section of ${args[1]}');
      expect(mine, greaterThan(other), reason: '$ids');
    })
    ..define('the enabled texts plugin {string}', (ctx, args) {
      _world(ctx).addTextPlugin(args[0]! as String);
    })
    ..define('the item {string} is dropped', (ctx, args) {
      final title = args[0]! as String;
      expect(_offeredTitles(ctx), contains(title));
      expect(_rows(ctx).map((r) => r.title), isNot(contains(title)));
    })
    ..define(
      'the library and the plugins {string} and {string} each receive {string} once',
      (ctx, args) {
        final w = _world(ctx);
        for (final f in [
          w.library,
          w.source(args[0]! as String),
          w.source(args[1]! as String),
        ]) {
          expect(f.calls.map((c) => c.query), [args[2]], reason: f.source.id);
        }
      },
    )
    ..define('the library answers after {int} ms', (ctx, args) {
      _world(ctx).library.latency = Duration(milliseconds: args[0]! as int);
    })
    ..define('the library contains the book {string}', (ctx, args) {
      _world(ctx).addBook(args[0]! as String);
    })
    ..define(
      'the library contains the book {string} by {string} with no recorded source',
      (ctx, args) =>
          _world(ctx).addBook(args[0]! as String, author: args[1]! as String),
    )
    ..define(
      'the library contains the book {string} recorded with the source plugin {string} and item id {string}',
      (ctx, args) {
        // The cost-authority scenarios read this key; the search scenarios
        // read the world's library (the recorded source in its source link).
        ctx['book-acquisition.library'] = {
          ...((ctx['book-acquisition.library'] as Set<String>?) ?? const {}),
          '${args[1]}|${args[0]}',
        };
        _world(ctx).addBook(
          args[0]! as String,
          plugin: args[1]! as String,
          item: args[2]! as String,
        );
      },
    )
    ..define('the library section holds results', (ctx, args) {
      final w = _world(ctx);
      expect(
        w.sectionOf(SearchStrings.libraryName).status,
        SourceStatus.results,
      );
    })
    ..define('the new items append after the {int} existing items', (
      ctx,
      args,
    ) async {
      final w = _world(ctx);
      final section = await w.pageLoaded(w.tappedSection!);
      final ids = [for (final r in section.results) r.itemId];
      final existing = args[0]! as int;
      expect(w.rowsBeforeTap, hasLength(existing));
      expect(ids.take(existing).toList(), w.rowsBeforeTap);
      expect(ids.length, greaterThan(existing));
      expect(ids.toSet(), hasLength(ids.length));
    })
    ..define('the offline banner reads {string}', (ctx, args) {
      expect(_world(ctx).state.banner, args[0]);
    })
    ..define('the pending call of {string} for {string} is cancelled', (
      ctx,
      args,
    ) async {
      await settle();
      final call = _world(ctx)
          .source(args[0]! as String)
          .callsFor(args[1]! as String)
          .single;
      expect(call.cancel.isCancelled, isTrue);
      expect(call.cancelledWhilePending, isTrue);
    })
    ..define('the pending host operations of {string} are aborted', (
      ctx,
      args,
    ) async {
      await settle();
      final calls = _world(ctx).source(args[0]! as String).calls;
      final cancelled = calls.where((c) => c.cancelledWhilePending).toList();
      expect(cancelled, isNotEmpty);
      expect(cancelled.every((c) => c.hostOperationsAborted), isTrue);
    })
    ..define('the pending page call of {string} is cancelled', (
      ctx,
      args,
    ) async {
      await settle();
      final call = _world(ctx)
          .source(args[0]! as String)
          .calls
          .singleWhere((c) => c.page != null);
      expect(call.cancel.isCancelled, isTrue);
      expect(call.cancelledWhilePending, isTrue);
    })
    ..define(
      'the plugin {string} is called with the query {string} and a null page token',
      (ctx, args) async {
        await settle();
        final call = _world(ctx)
            .source(args[0]! as String)
            .callsFor(args[1]! as String)
            .last;
        expect(call.page, isNull);
      },
    )
    ..define(
      'the plugin {string} is called with the query {string} and the page token {string}',
      (ctx, args) async {
        final w = _world(ctx);
        await w.pageLoaded(args[0]! as String);
        final calls = w.source(args[0]! as String).callsFor(args[1]! as String);
        expect(calls.last.page, args[2]);
      },
    )
    ..define('the plugin {string} is excluded from the next search', (
      ctx,
      args,
    ) async {
      final w = _world(ctx);
      final prefs = await w.prefs();
      final id = w.source(args[0]! as String).source.id;
      final candidate = applyIncludePreferences(
        w.candidates,
        prefs,
      ).singleWhere((c) => c.searcher.source.id == id);
      expect(candidate.isEligible, isFalse);
    })
    ..define(
      'the plugin {string} is queried for {string} without user action',
      (ctx, args) async {
        final w = _world(ctx);
        await w.pass(searchSourceDeadline);
        expect(
          w.source(args[0]! as String).callsFor(args[1]! as String),
          hasLength(1),
        );
        expect(w.issued, hasLength(1));
      },
    )
    ..define('the plugin {string} receives no search call', (ctx, args) async {
      final w = _world(ctx);
      await w.pass(searchSourceDeadline);
      expect(w.source(args[0]! as String).calls, isEmpty);
    })
    ..define(
      'the plugin {string} receives no second search call within {int} seconds',
      (ctx, args) async {
        final w = _world(ctx);
        final name = args[0]! as String;
        final fake = w.source(name);
        await w.finished(name);
        expect(fake.calls, hasLength(1));
        // Retry until just before the wait is over: the host holds back.
        await w.pass(Duration(seconds: (args[1]! as int) - 1));
        w.coordinator.retry(fake.source.id, generation: w.state.generation);
        await w.pass(const Duration(milliseconds: 500));
        expect(fake.calls, hasLength(1), reason: 'called during the back-off');
        expect(w.sectionOf(name).status, SourceStatus.rateLimited);
      },
    )
    ..define('the plugin {string} receives the query {string}', (
      ctx,
      args,
    ) async {
      final w = _world(ctx);
      await w.pass(searchSourceDeadline);
      expect(
        w.source(args[0]! as String).calls.map((c) => c.query),
        contains(args[1]),
      );
      w.queriedPlugin = args[0]! as String;
    })
    ..define(
      'the plugin {string} returns the item {string} by {string} with the availability {string}',
      (ctx, args) => _offerItems(ctx, args[0]! as String, [
        _Offer(args[1]! as String, args[2]! as String, args[3]! as String),
      ]),
    )
    ..define(
      'the plugin {string} returns the item {string} by {string} with the availability {string} and the tags {string}',
      (ctx, args) => _offerItems(ctx, args[0]! as String, [
        _Offer(
          args[1]! as String,
          args[2]! as String,
          args[3]! as String,
          tags: _tagList(args[4]),
        ),
      ]),
    )
    ..define('the item {string} has the tags {string}', (ctx, args) {
      final row = _rows(ctx).singleWhere((r) => r.title == args[0]);
      expect(row.tags, _tagList(args[1]));
    })
    ..define(
      'the plugin {string} returns the item {string} titled {string} by {string}',
      (ctx, args) => _world(ctx).addHintedPlugin(args[0]! as String, [
        (args[1]! as String, args[2]! as String, args[3]! as String),
      ]),
    )
    ..define(
      'the plugin {string} returns the item {string} with a price availability',
      (ctx, args) => _offerItems(ctx, args[0]! as String, [
        _Offer(args[1]! as String, 'Bram Stoker', 'price'),
      ]),
    )
    ..define('the plugins {string} and {string} receive no search call', (
      ctx,
      args,
    ) {
      final w = _world(ctx);
      for (final name in [args[0]! as String, args[1]! as String]) {
        expect(w.source(name).calls, isEmpty, reason: name);
      }
    })
    ..define('the recent searches are empty', (ctx, args) async {
      expect(await _world(ctx).history.list(), isEmpty);
    })
    ..define('the recent searches list is offered', (ctx, args) {
      // Below the floor the controller issues nothing, which is what makes the
      // screen show its recent searches.
      final w = _world(ctx);
      expect(isQueryable(normalizeQuery(ctx[_typedKey]! as String)), isFalse);
      expect(w.issued, isEmpty);
    })
    ..define(
      'the recent searches read, most recent first, {string}, {string} and {string}',
      (ctx, args) async {
        expect(await _world(ctx).history.list(), args.cast<String>());
      },
    )
    ..define(
      'the recent searches were recorded in this order: {string}, {string} and {string}',
      (ctx, args) async {
        final w = _world(ctx);
        for (final query in args.cast<String>()) {
          expect(await w.history.record(query), isTrue);
          w.advance(1000);
        }
      },
    )
    ..define('the retry action of {string} is disabled', (ctx, args) async {
      final section = await _world(ctx).finished(args[0]! as String);
      expect(sectionAction(section), SearchStrings.tryAgain);
      expect(sectionActionEnabled(section), isFalse);
    })
    ..define('the row of {string} is marked {string}', (ctx, args) async {
      await _world(ctx).allFinished();
      final row = _world(ctx).rowOf(args[0]! as String);
      expect([row.badge?.label, row.libraryHint], contains(args[1]));
    })
    ..define('the row of {string} remains in the section of {string}', (
      ctx,
      args,
    ) async {
      await _world(ctx).allFinished();
      final w = _world(ctx);
      final ids = [
        for (final r in w.sectionOf(args[1]! as String).results) r.itemId,
      ];
      expect(ids, contains(args[0]));
    })
    ..define(
      'the search state has no section and no filter chip for {string} or {string}',
      (ctx, args) {
        // Filter chips are one per queried section (source filter chips), so a
        // source without a section in any state has no chip either.
        final w = _world(ctx);
        for (final name in [args[0]! as String, args[1]! as String]) {
          final id = w.source(name).source.id;
          for (final state in [...w.states, w.state]) {
            expect(state.stateOf(id), isNull, reason: name);
          }
        }
      },
    )
    ..define('the search state has no section for {string}', (ctx, args) {
      final w = _world(ctx);
      final id = w.source(args[0]! as String).source.id;
      for (final state in [...w.states, w.state]) {
        expect(state.stateOf(id), isNull, reason: args[0]! as String);
      }
    })
    ..define('the search state holds only results for {string}', (ctx, args) {
      final w = _world(ctx);
      expect(w.state.query, args[0]);
      final rows = w.state.sections.expand((x) => x.state.results).toList();
      expect(rows, isNotEmpty);
      expect(rows.map((r) => queryOfResult[r]).toSet(), {args[0]});
    })
    ..define('the section of {string} has no {string} action', (
      ctx,
      args,
    ) async {
      final section = await _world(ctx).pageLoaded(args[0]! as String);
      expect(sectionFooterAction(section), isNot(args[1]));
      expect(section.canLoadMore, isFalse);
    })
    ..define('the section of {string} holds results', (ctx, args) async {
      final section = await _world(ctx).finished(args[0]! as String);
      expect(section.status, SourceStatus.results);
    })
    ..define('the section of {string} holds {int} items', (ctx, args) async {
      final section = await _world(ctx).finished(args[0]! as String);
      expect(section.results, hasLength(args[1]! as int));
    })
    ..define(
      'the section of {string} is an error naming {string} with the action {string}',
      (ctx, args) async {
        final name = args[0]! as String;
        final section = await _world(ctx).finished(name);
        expect(section.status, SourceStatus.failed);
        expect(sectionMessage(section, sourceName: name), contains(args[1]!));
        expect(sectionAction(section), args[2]);
        expect(sectionActionEnabled(section), isTrue);
      },
    )
    ..define('the section of {string} is loading', (ctx, args) {
      expect(
        _world(ctx).sectionOf(args[0]! as String).status,
        SourceStatus.searching,
      );
    })
    ..define(
      'the section of {string} shows only the first item with the id {string}',
      (ctx, args) async {
        final section = await _world(ctx).finished(args[0]! as String);
        final matching = section.results.where((r) => r.itemId == args[1]);
        expect(matching, hasLength(1));
        expect(matching.single.title, 'First');
      },
    )
    ..define('the section of {string} shows {string}', (ctx, args) async {
      final name = args[0]! as String;
      final section = await _world(ctx).finished(name);
      expect(sectionMessage(section, sourceName: name), args[1]);
    })
    ..define(
      'the section of {string} shows {string} with the action {string}',
      (ctx, args) {
        final section = _world(ctx).sectionOf(args[0]! as String);
        expect(sectionMessage(section), args[1]);
        expect(sectionAction(section), args[2]);
      },
    )
    ..define('the section of {string} still holds {int} items', (
      ctx,
      args,
    ) async {
      final section = await _world(ctx).pageLoaded(args[0]! as String);
      expect(section.results, hasLength(args[1]! as int));
    })
    ..define('the sections are ordered {string} then {string}', (ctx, args) {
      final w = _world(ctx);
      final first = w.source(args[0]! as String).source.id;
      final second = w.source(args[1]! as String).source.id;
      final withBoth = [
        ...w.states,
        w.state,
      ].where((s) => s.stateOf(first) != null && s.stateOf(second) != null);
      expect(withBoth, isNotEmpty);
      for (final state in withBoth) {
        final ids = [for (final x in state.sections) x.source.id];
        expect(ids.indexOf(first), lessThan(ids.indexOf(second)));
      }
    })
    ..define('the sources receive only the first {int} characters', (
      ctx,
      args,
    ) {
      final w = _world(ctx);
      final limit = args[0]! as int;
      expect(w.issued.map((e) => e.text), [
        (ctx[_pastedKey]! as String).substring(0, limit),
      ]);
    })
    ..define('the spoken label of the row of {string} includes {string}', (
      ctx,
      args,
    ) async {
      final w = _world(ctx);
      await w.allFinished();
      expect(
        w.rowOf(args[0]! as String).spokenLabel,
        contains(args[1]! as String),
      );
    })
    ..define('the spoken label of {string} is {string}', (ctx, args) {
      final row = _rows(ctx).singleWhere((r) => r.title == args[0]);
      expect(row.spokenLabel, args[1]);
    })
    ..define('the truncation is logged to the log of {string}', (
      ctx,
      args,
    ) async {
      final w = _world(ctx);
      final name = args[0]! as String;
      await w.finished(name);
      final entries = w.searchLog.entries.where(
        (e) => e.pluginId == w.source(name).source.id,
      );
      expect(entries, hasLength(1));
      expect(entries.single.message, contains('truncated'));
      expect(entries.single.counts, {'dropped': 450, 'limit': 50});
    })
    ..define('the user changes the query to {string} before the page arrives', (
      ctx,
      args,
    ) async {
      final w = _world(ctx);
      final name = w.tappedSection!;
      final pending = w.source(name).calls.last;
      expect(pending.page, isNotNull);
      expect(pending.finished, isFalse, reason: 'page still pending');
      // Submitting issues the query at once (no debounce wait).
      w.controller.submit(args[0]! as String);
      await settle();
      expect(pending.finished, isFalse, reason: 'changed before it arrived');
    })
    ..define('the user changes the query to {string} before {string} answers', (
      ctx,
      args,
    ) async {
      final w = _world(ctx);
      final pending = w.source(args[1]! as String).calls.last;
      expect(pending.finished, isFalse, reason: 'still pending');
      w.controller.onChanged(args[0]! as String);
      await w.pass(libraryQueryDelay);
      expect(pending.finished, isFalse, reason: 'changed before it answered');
    })
    ..define('the user clears all recent searches and confirms', (
      ctx,
      args,
    ) async {
      await _world(ctx).history.clear();
    })
    ..define('the user pastes {int} characters into the query field', (
      ctx,
      args,
    ) {
      final pasted = List.generate(
        args[0]! as int,
        (i) => 'abcdefghij'[i % 10],
      ).join();
      ctx[_pastedKey] = pasted;
      _world(ctx)
        ..controller.onChanged(pasted)
        ..advance(300);
    })
    ..define('the user searched {string}', (ctx, args) async {
      _world(ctx).controller.submit(args[0]! as String);
      await settle();
    })
    ..define('the user searches {string}', (ctx, args) async {
      _world(ctx).controller.submit(args[0]! as String);
      await settle();
    })
    ..define('the user submits the query {string}', (ctx, args) async {
      final w = _world(ctx);
      final query = args[0]! as String;
      // The screen records a submitted query and runs it.
      await w.history.record(query);
      w.controller.submit(query);
      await settle();
    })
    ..define('the user taps {string} in the section of {string}', (
      ctx,
      args,
    ) async {
      final w = _world(ctx);
      final name = args[1]! as String;
      // Let the source finish first (at most its deadline).
      for (
        var waited = Duration.zero;
        w.sectionOf(name).status == SourceStatus.searching &&
            waited < searchSourceDeadline;
        waited += const Duration(milliseconds: 100)
      ) {
        await w.pass(const Duration(milliseconds: 100));
      }
      w.tappedSection = name;
      final footer = sectionFooterAction(w.sectionOf(name));
      if (footer != null && footer == args[0]) {
        // A footer action pages the section; it is not a section retry.
        w.rowsBeforeTap = [for (final r in w.sectionOf(name).results) r.itemId];
        expect(
          w.coordinator.loadMore(
            w.source(name).source.id,
            generation: w.state.generation,
          ),
          isTrue,
        );
        await settle();
        return;
      }
      expect(sectionAction(w.sectionOf(name)), args[0]);
      w.callsBeforeRetry = {for (final f in w.allSources) f: f.calls.length};
      expect(
        w.coordinator.retry(
          w.source(name).source.id,
          generation: w.state.generation,
        ),
        isTrue,
      );
      await settle();
    })
    ..define('the user types the query {string}', (ctx, args) {
      ctx[_typedKey] = args[0]! as String;
      _world(ctx)
        ..controller.onChanged(args[0]! as String)
        ..advance(300);
    })
    ..define(
      'the user types {string} and presses the search action after {int} ms',
      (ctx, args) {
        final text = args[0]! as String;
        _world(ctx)
          ..controller.onChanged(text)
          ..advance(args[1]! as int)
          ..controller.submit(text);
      },
    )
    ..define(
      'the user types {string} one character at a time with {int} ms between keystrokes',
      (ctx, args) {
        final text = args[0]! as String;
        final gap = args[1]! as int;
        final w = _world(ctx);
        final chars = text.runes.map(String.fromCharCode).toList();
        for (var i = 1; i <= chars.length; i++) {
          w.controller.onChanged(chars.take(i).join());
          if (i < chars.length) w.advance(gap);
        }
      },
    )
    ..define('{int} ms pass on the search clock', (ctx, args) async {
      await _world(ctx).pass(Duration(milliseconds: args[0]! as int));
    })
    ..define('{int} seconds pass on the search clock', (ctx, args) async {
      await _world(ctx).pass(Duration(seconds: args[0]! as int));
    })
    ..define('{string} appears once in the recent searches', (ctx, args) async {
      final list = await _world(ctx).history.list();
      expect(list.where((q) => q == args[0]), hasLength(1));
    })
    ..define('{string} for {string} is off', (ctx, args) async {
      expect(args[0], 'Include in search');
      final w = _world(ctx);
      final prefs = await w.prefs();
      expect(
        prefs.isIncluded(w.source(args[1]! as String).source.pluginId),
        isFalse,
      );
    })
    ..define('{string} is switched off for {string}', (ctx, args) async {
      expect(args[0], 'Include in search');
      final w = _world(ctx);
      final prefs = await w.prefs();
      await prefs.setIncluded(
        w.source(args[1]! as String).source.pluginId,
        false,
      );
    });
}
