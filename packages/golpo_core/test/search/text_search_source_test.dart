@Timeout(Duration(seconds: 30))
library;

// Task 1.16 of add-companion-texts: the text sections of a search over fake
// `texts` plugins: sections, states, the hostile plugin, the format filter,
// the "Include in search" switch and the dedupe of texts on the device.
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:golpo_core/search/testing.dart';
import 'package:test/test.dart';

import '../support/search_fakes.dart';

SearchSource textSource(String name) => SearchSource.text(
  id: 'org.example.${name.toLowerCase()}',
  displayName: name,
);

Map<String, Object?> rawItem(
  String id, {
  Object? title,
  List<String> formats = const ['epub'],
  Object? sizeBytes,
}) => {
  'id': id,
  'title': title ?? 'Text $id',
  'authors': ['Author'],
  'formats': [
    for (final f in formats) {'format': f, 'sizeBytes': ?sizeBytes},
  ],
};

TextSearchPageAnswer validated(Object? json) {
  final result = validateTextSearchResult(
    json,
    ContractContext(allowlist: DomainAllowlist.none),
  );
  return TextSearchPageAnswer(
    (result as ContractAccepted<TextSearchPage>).value,
  );
}

final class _ThrowingPort implements TextSearchPort {
  @override
  Future<TextSearchAnswer> searchTexts(
    String pluginId,
    String query,
    String? page,
    CancelToken cancel,
  ) async => throw StateError('boom');
}

void main() {
  late FakeClock clock;
  late FakeSearchConnectivity net;
  late SearchCoordinator coordinator;
  late Map<String, TextBackedSearcher> plugins;
  late Set<String> excluded;
  late List<SourceSearcher> extra;
  var generation = 0;

  TextBackedSearcher add(
    String name,
    TextSearchAnswer Function(String, String?) answer, {
    Duration latency = Duration.zero,
  }) => plugins[name] = TextBackedSearcher(
    textSource(name),
    clock: clock,
    answer: answer,
    latency: latency,
  );

  QueryIssued issue(String text) =>
      QueryIssued(text, ++generation, CancelToken());

  Future<void> run(String query) async {
    coordinator.search(issue(query));
    await advanceGradually(clock, const Duration(seconds: 20));
  }

  SourceState of(String name) =>
      coordinator.state.stateOf(textSource(name).id)!;

  TextSearchView view({
    TextFormatFilter filter = TextFormatFilter.all,
    TextOnDeviceIndex? device,
  }) => TextSearchView.of(coordinator.state, filter: filter, device: device);

  setUp(() {
    generation = 0;
    clock = FakeClock();
    net = FakeSearchConnectivity();
    plugins = {};
    excluded = {};
    extra = [];
    coordinator = SearchCoordinator(
      clock: clock,
      connectivity: net,
      candidates: () => [
        for (final p in [...plugins.values, ...extra])
          SearchCandidate.plugin(
            p,
            enabled: true,
            includedInSearch: !excluded.contains(p.source.pluginId),
            capabilities: const {PluginCapability.texts},
          ),
      ],
    );
  });

  tearDown(() async {
    coordinator.dispose();
    await net.dispose();
  });

  test('the Link a text query is the title and the author', () {
    expect(linkTextQuery('Dracula', 'Bram Stoker'), 'Dracula Bram Stoker');
    expect(linkTextQuery(' Dracula ', null), 'Dracula');
    expect(linkTextQuery('Dracula', '  '), 'Dracula');
  });

  test('one section per plugin, in plugin order, each with its rows', () async {
    add('Beta', (_, _) => textPageOf([testTextItem('b1')]));
    add('Alpha', (_, _) => textPageOf([testTextItem('a1')]));
    await run('dracula');
    final names = view().sections.map((s) => s.source.displayName);
    expect(names, ['Beta', 'Alpha']);
    expect(of('Beta').results.single.itemId, 'b1');
    expect(of('Alpha').results.single.itemId, 'a1');
  });

  test('plugins are queried together; a slow one times out alone', () async {
    add('Fast', (_, _) => textPageOf([testTextItem('f1')]));
    add(
      'Slow',
      (_, _) => textPageOf([testTextItem('s1')]),
      latency: const Duration(minutes: 5),
    );
    await run('dracula');
    expect(of('Fast').status, SourceStatus.results);
    expect(of('Slow').status, SourceStatus.timedOut);
    expect(plugins['Slow']!.calls.single.cancel.isCancelled, isTrue);
  });

  test('a throwing plugin fails alone', () async {
    add('Good', (_, _) => textPageOf([testTextItem('g1')]));
    extra.add(
      TextSearchSource(
        source: textSource('Broken'),
        port: _ThrowingPort(),
        clock: clock,
      ),
    );
    await run('dracula');
    expect(of('Good').status, SourceStatus.results);
    expect(of('Broken').status, SourceStatus.failed);
  });

  test('sign-in needed and rate limited are their own states', () async {
    add('Locked', (_, _) => const TextSearchRefusal(SourceStatus.needsSignIn));
    add(
      'Busy',
      (_, _) => const TextSearchRefusal(
        SourceStatus.rateLimited,
        retryAfterSeconds: 30,
      ),
    );
    add('Open', (_, _) => textPageOf([testTextItem('o1')]));
    await run('dracula');
    expect(of('Locked').status, SourceStatus.needsSignIn);
    expect(of('Busy').status, SourceStatus.rateLimited);
    expect(of('Busy').retryAfterSeconds, 30);
    expect(of('Open').status, SourceStatus.results);
  });

  test('an empty answer is the empty state', () async {
    add('Nothing', (_, _) => textPageOf([]));
    await run('dracula');
    expect(of('Nothing').status, SourceStatus.empty);
  });

  test('offline: no call is made; online again resumes the search', () async {
    net.isOnline = false;
    add('Alpha', (_, _) => textPageOf([testTextItem('a1')]));
    await run('dracula');
    expect(of('Alpha').status, SourceStatus.offline);
    expect(plugins['Alpha']!.calls, isEmpty);
    net.isOnline = true;
    await advanceGradually(clock, const Duration(seconds: 20));
    expect(plugins['Alpha']!.calls, hasLength(1));
    expect(of('Alpha').status, SourceStatus.results);
  });

  test('Retry after a failure asks the plugin again', () async {
    var fail = true;
    add(
      'Flaky',
      (_, _) => fail
          ? const TextSearchRefusal(SourceStatus.failed)
          : textPageOf([testTextItem('x')]),
    );
    await run('dracula');
    expect(of('Flaky').status, SourceStatus.failed);
    fail = false;
    expect(
      coordinator.retry(textSource('Flaky').id, generation: generation),
      isTrue,
    );
    await advanceGradually(clock, const Duration(seconds: 20));
    expect(of('Flaky').status, SourceStatus.results);
  });

  test('a new query cancels the old one; late results are dropped', () async {
    add(
      'Slowish',
      (q, _) => textPageOf([testTextItem(q)]),
      latency: const Duration(seconds: 5),
    );
    coordinator.search(issue('first'));
    await advanceGradually(clock, const Duration(seconds: 1));
    coordinator.search(issue('second'));
    await advanceGradually(clock, const Duration(seconds: 20));
    expect(plugins['Slowish']!.calls.first.cancel.isCancelled, isTrue);
    expect(of('Slowish').results.map((r) => r.itemId), ['second']);
  });

  test('a plugin switched off in "Include in search" gets no call', () async {
    add('On', (_, _) => textPageOf([testTextItem('o1')]));
    add('Off', (_, _) => textPageOf([testTextItem('f1')]));
    excluded.add(textSource('Off').pluginId);
    await run('dracula');
    expect(plugins['Off']!.calls, isEmpty);
    expect(view().sections.map((s) => s.source.displayName), ['On']);
  });

  group('a hostile plugin', () {
    test('cannot break its section or another plugin\'s', () async {
      add('Honest', (_, _) => textPageOf([testTextItem('h1')]));
      add(
        'Hostile',
        (_, _) => validated({
          'items': [
            rawItem('real', title: 'A\u202Ebad\u0000 title\u200B'),
            rawItem('x' * 5000),
            rawItem('long', title: 'T' * 100000),
            rawItem('pdf', formats: ['pdf']),
            rawItem('both', formats: ['pdf', 'txt']),
            // Claims another plugin's id: only an item id, so it stays here.
            {
              ...rawItem('org.example.honest'),
              'pluginId': 'org.example.honest',
            },
            for (var i = 0; i < 10000; i++) rawItem('n$i'),
          ],
          'nextPage': 'p' * 5000,
        }),
      );
      await run('dracula');
      final rows = of('Hostile').results;
      expect(rows.length, lessThanOrEqualTo(searchPageLimit));
      expect(rows.length, lessThanOrEqualTo(ContractLimits.maxTextSearchItems));
      expect(of('Hostile').nextPage, isNull);
      for (final r in rows) {
        expect(r.source, textSource('Hostile'));
        expect(r.title.length, lessThanOrEqualTo(300));
        expect(r.title, isNot(matches(RegExp('[\u0000-\u001f\u202e\u200b]'))));
        expect(r.itemId.length, lessThanOrEqualTo(256));
        expect(r.itemId, isNot('pdf'));
      }
      expect(rows.map((r) => r.itemId), contains('both'));
      expect(rows.singleWhere((r) => r.itemId == 'both').formats, ['TXT']);
      expect(of('Honest').results.single.itemId, 'h1');
      expect(
        plugins['Hostile']!.pluginIds.single,
        textSource('Hostile').pluginId,
      );
    });

    test('an answer with nothing readable is an invalid response', () async {
      add(
        'Garbage',
        (_, _) => validated({
          'items': [
            rawItem('a', formats: ['pdf']),
          ],
        }),
      );
      await run('dracula');
      expect(of('Garbage').status, SourceStatus.empty);
    });
  }, tags: 'security');

  group('the format filter', () {
    setUp(() {
      add(
        'Store',
        (_, _) => validated({
          'items': [
            rawItem('e', formats: ['epub'], sizeBytes: 1100000),
            rawItem('t', formats: ['txt'], sizeBytes: 800000),
            rawItem('b', formats: ['txt', 'epub']),
          ],
        }),
      );
    });

    test('keeps only texts offering the format, with its size', () async {
      await run('dracula');
      final all = view().sections.single.rows;
      expect(all.map((r) => r.result.itemId), ['e', 't', 'b']);
      final epub = view(filter: TextFormatFilter.epub).sections.single.rows;
      expect(epub.map((r) => r.result.itemId), ['e', 'b']);
      expect(epub.first.offer.sizeBytes, 1100000);
      expect(epub.every((r) => r.offer.format == TextFormat.epub), isTrue);
      final mobi = view(filter: TextFormatFilter.mobi).sections.single;
      expect(mobi.rows, isEmpty);
      expect(mobi.allFilteredOut, isTrue);
    });

    test('a multi-format text is fetched in the preferred format', () async {
      await run('dracula');
      final both = view().sections.single.rows.last;
      expect(both.offer.format, TextFormat.epub);
      final txt = view(filter: TextFormatFilter.txt).sections.single.rows;
      expect(txt.last.offer.format, TextFormat.txt);
    });
  });

  group('already on this device', () {
    TextOnDeviceIndex index() => TextOnDeviceIndex.of([
      CompanionTextLink(
        id: 'text-1',
        bookId: null,
        format: TextFormat.epub,
        title: 'Text e',
        authors: 'Author',
        language: null,
        sourceKind: TextSourceKind.plugin,
        pluginId: textSource('Store').pluginId,
        pluginItemId: 'e',
        size: 10,
        sha256: 'a' * 64,
        convertedVersion: 1,
        wholeBookEstimate: false,
        importedAt: DateTime.utc(2026),
      ),
      CompanionTextLink(
        id: 'text-2',
        bookId: 'book-1',
        format: TextFormat.txt,
        title: 'Text t',
        authors: 'Author',
        language: null,
        sourceKind: TextSourceKind.plugin,
        pluginId: textSource('Other').pluginId,
        pluginItemId: 't',
        size: 10,
        sha256: 'b' * 64,
        convertedVersion: 1,
        wholeBookEstimate: false,
        importedAt: DateTime.utc(2026),
      ),
    ]);

    setUp(() {
      add(
        'Store',
        (_, _) => textPageOf([
          testTextItem('e'),
          testTextItem('t', formats: [TextFormat.txt]),
        ]),
      );
    });

    test('a stored (plugin, item, format) moves to the group', () async {
      await run('dracula');
      final v = view(device: index());
      expect(v.alreadyOnDevice.map((r) => r.result.itemId), ['e']);
      expect(v.alreadyOnDevice.single.onDevice!.textId, 'text-1');
      expect(v.alreadyOnDevice.single.onDevice!.isLinked, isFalse);
      // Same item id under another plugin is another text.
      expect(v.sections.single.rows.map((r) => r.result.itemId), ['t']);
    });

    test('the same item in another format is still offered', () async {
      await run('dracula');
      final v = view(filter: TextFormatFilter.txt, device: index());
      expect(v.alreadyOnDevice, isEmpty);
    });
  });
}
