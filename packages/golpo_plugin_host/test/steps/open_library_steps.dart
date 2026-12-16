/// Steps of `features/plugin-open-library/import-enrichment.feature` (task
/// REF-308): the REAL Open Library bundle behind the real host and its
/// enrichment service, answered by the plugin's recorded fixtures through the
/// hermetic HTTPS harness ([OpenLibraryWorld]).
library;

import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/open_library_world.dart';

const _worldKey = 'openLibrary.world';
const _bookKey = 'openLibrary.book';

// The recorded low-confidence case (fixtures README, `weakMatch`).
const _weakTitle = 'Synthetic Weak Match';
const _weakAuthor = 'Unknown Writer';

OpenLibraryWorld _world(ScenarioContext ctx) =>
    ctx[_worldKey]! as OpenLibraryWorld;

Future<LibraryBook> _book(ScenarioContext ctx) =>
    _world(ctx).book(ctx[_bookKey]! as String);

/// Registers the Open Library enrichment steps.
void registerOpenLibrarySteps(StepRegistry registry) {
  registry
    ..given('the Open Library plugin is loaded on the harness', (
      ctx,
      args,
    ) async {
      final world = await OpenLibraryWorld.start();
      addTearDown(world.close);
      ctx[_worldKey] = world;
      // Seeded from the app's bundled copy, enabled and first-party.
      final ids = await world.host.metadataPluginIds();
      expect(ids, [openLibraryId]);
    })
    ..when('the user disables Open Library and imports a book', (
      ctx,
      args,
    ) async {
      final world = _world(ctx);
      expect(await world.host.state.disable(openLibraryId), isA<Disabled>());
      final book = await world.importAndEnrich(
        'Dracula',
        author: 'Bram Stoker',
      );
      ctx[_bookKey] = book.id;
    })
    ..then('no request is made to Open Library and the book keeps its '
        'embedded metadata', (ctx, args) async {
      final world = _world(ctx);
      expect(world.apiRequests, isEmpty);
      expect(world.https.requests, isEmpty);
      expect(await world.host.metadataPluginIds(), isEmpty);
      final book = await _book(ctx);
      expect(book.title, 'Dracula');
      expect(book.author, 'Bram Stoker');
      expect(book.coverPath, isNull);
      expect(await world.record(book.id), isNull);
    })
    ..when('the best Open Library candidate has confidence below the host '
        'threshold', (ctx, args) async {
      final world = _world(ctx);
      final book = await world.importAndEnrich(_weakTitle, author: _weakAuthor);
      ctx[_bookKey] = book.id;
      // The real plugin was called, through the host, once.
      expect(world.apiRequests, hasLength(1));
      final record = await world.record(book.id);
      expect(record, isNotNull);
      expect(record!.candidates, isNotEmpty);
      expect(
        record.candidates.first.confidence,
        lessThan(metadataAutoApplyConfidence),
      );
    })
    ..then('the book is not changed until the user chooses an Open Library '
        'candidate', (ctx, args) async {
      final world = _world(ctx);
      final book = await _book(ctx);
      expect(book.title, _weakTitle);
      expect(book.author, _weakAuthor);
      expect(book.coverPath, isNull);
      // The candidates wait for the user's choice.
      final record = await world.record(book.id);
      expect(record!.state, EnrichmentState.needsChoice);
      expect(record.candidates, isNotEmpty);
      // Nothing but read-only requests reached Open Library.
      expect(world.apiRequests.every((r) => r.method == 'GET'), isTrue);
    });
}
