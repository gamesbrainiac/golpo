/// Steps of `features/search-to-listen/journey.feature` (SRD-401): the
/// journey from a search to listening on real parts over fakes. The search is
/// the real [SearchCoordinator] over a fake plugin, the acquisition is the
/// steps of `book-acquisition` (the real controller over the fixture
/// `credit-store`), and its enqueued request goes to the real download
/// manager of [DownloadPlaybackRig], which plays and hands off. The steps of
/// the deferred scenarios fail when run: the task named by their tag builds
/// them.
library;

import 'dart:async';
import 'dart:convert';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:test/test.dart';

import '../support/download_manager_rig.dart';
import '../support/download_playback_rig.dart';
import '../support/search_fakes.dart';
import 'book_acquisition_steps.dart' show acquisitionDownloadSink;
import 'registry.dart';

const _key = 'search-to-listen.world';
const _rowsKey = 'unified-search.rows';

/// The search side: the library (empty) and one plugin on one fake clock.
final class _OnlineAlways implements SearchConnectivity {
  @override
  bool get isOnline => true;

  @override
  Stream<bool> get changes => const Stream.empty();
}

final class _Journey {
  _Journey() {
    library = FakeSearcher(
      SearchSource.library,
      clock: clock,
      sequence: sequence,
      items: (self, query) => const [],
    );
    coordinator = SearchCoordinator(
      clock: clock,
      connectivity: _OnlineAlways(),
      candidates: () => candidates,
    );
    controller = QueryController(
      clock: clock,
      listener: coordinator.onQueryEvent,
    );
    candidates.add(SearchCandidate.library(library));
    addTearDown(() {
      controller.dispose();
      coordinator.dispose();
    });
  }

  final clock = FakeClock(DateTime.utc(2026, 12, 1));
  final sequence = FakeSequence();
  final candidates = <SearchCandidate>[];
  late final FakeSearcher library;
  late final SearchCoordinator coordinator;
  late final QueryController controller;
  FakeSearcher? plugin;
  SearchResultVm? tapped;

  /// The real download manager, book source, hand-off and player; made when
  /// the acquisition's request is handed over.
  DownloadPlaybackRig? _rig;
  Duration? positionBeforeHandOff;

  DownloadPlaybackRig get rig =>
      _rig ?? (throw StateError('The download was not queued yet'));

  /// The id the fixture gives [plugin] (what the library records as source).
  static String idOf(String plugin) =>
      loadFakePluginFixtures()[plugin]!['id']! as String;

  /// The item id the fixture's details have for [title].
  static String detailsIdOf(String plugin, String title) {
    final details =
        ((loadFakePluginFixtures()[plugin]!['fake']! as Map)['details']!
                as List)
            .cast<Map<String, Object?>>();
    return details.singleWhere((d) => d['title'] == title)['id']! as String;
  }

  Future<void> queue(ScenarioContext ctx, String title, int files) async {
    final sink = acquisitionDownloadSink(ctx);
    final request = sink.requests.single;
    expect(request.title, title);
    final made = _rig = DownloadPlaybackRig();
    addTearDown(made.close);
    final outcome = await made.downloads.manager.enqueue(
      DownloadRequest(
        pluginId: request.pluginId,
        itemId: request.itemId,
        title: request.title,
        author: request.author,
        descriptor: DownloadManagerRig.descriptor(
          slug: request.itemId,
          files: files,
        ),
        metadataJson: jsonEncode({
          downloadPlaybackKey: downloadPlaybackMetadata(
            fileNames: const [],
            fileDurations: List.filled(files, rigFileLength),
            chapters: const [],
          ),
        }),
      ),
    );
    final record = (outcome as EnqueueAccepted).record;
    made.downloads.entryIds[title] = record.entry.id;
    ctx['$_key.book'] = record.entry.bookId;
    await made.settle();
  }
}

_Journey _journey(ScenarioContext ctx) =>
    (ctx[_key] as _Journey?) ?? (ctx[_key] = _Journey());

String _book(ScenarioContext ctx) => ctx['$_key.book']! as String;

Never _later(String task, String step) =>
    throw UnimplementedError('Step not implemented ($task): $step');

/// Registers the steps of the search-to-listen journey.
void registerSearchToListenSteps(StepRegistry registry) {
  registry
    ..define(
      'the journey\'s search plugin {string} offers {string} by {string} for {int} credit',
      (ctx, args) {
        final j = _journey(ctx);
        final name = args[0]! as String;
        final id = _Journey.idOf(name);
        final source = SearchSource.plugin(id: id, displayName: name);
        final title = args[1]! as String;
        final fake = j.plugin = FakeSearcher(
          source,
          clock: j.clock,
          sequence: j.sequence,
          items: (self, query) => [
            SearchResultVm(
              source: source,
              itemId: _Journey.detailsIdOf(name, title),
              title: title,
              authors: [args[2]! as String],
              badge: SearchBadge.credit(args[3]! as int),
            ),
          ],
        );
        j.candidates.add(
          SearchCandidate.plugin(
            fake,
            enabled: true,
            capabilities: const {PluginCapability.search},
          ),
        );
      },
    )
    ..define('the user searches for {string} in the journey', (
      ctx,
      args,
    ) async {
      final j = _journey(ctx);
      j.controller.submit(args[0]! as String);
      await advanceGradually(j.clock, const Duration(seconds: 1));
      final section = j.coordinator.state.stateOf(j.plugin!.source.id);
      expect(section?.status, SourceStatus.results);
      ctx[_rowsKey] = section!.results;
    })
    ..define(
      'the journey\'s result {string} from {string} is badged {string}',
      (ctx, args) {
        final j = _journey(ctx);
        final section = j.coordinator.state.stateOf(j.plugin!.source.id)!;
        expect(j.plugin!.source.displayName, args[1]);
        final row = section.results.singleWhere((r) => r.title == args[0]);
        expect(row.badge?.label, args[2]);
      },
    )
    ..define('the user taps the journey\'s result {string}', (ctx, args) {
      final j = _journey(ctx);
      final row = [
        for (final s in j.coordinator.state.sections) ...s.state.results,
      ].singleWhere((r) => r.title == args.single);
      // The row opens the plugin's details of the same title, by item id.
      expect(
        row.itemId,
        _Journey.detailsIdOf(j.plugin!.source.displayName, row.title),
      );
      j.tapped = row;
    })
    ..define(
      'the journey\'s download of {string} is queued in the download manager with {int} files',
      (ctx, args) =>
          _journey(ctx).queue(ctx, args[0]! as String, args[1]! as int),
    )
    ..define('the journey\'s library holds no book', (ctx, args) {
      final rig = _journey(ctx).rig;
      expect(rig.service.books, isEmpty);
      expect(rig.library.order, isEmpty);
    })
    ..define(
      'the journey\'s queue holds {string} once, waiting for its first file',
      (ctx, args) async {
        final rig = _journey(ctx).rig;
        final entries = await rig.downloads.store.queue();
        final mine = entries.where((e) => e.title == args.single).toList();
        expect(mine, hasLength(1));
        expect(mine.single.bookId, _book(ctx));
        expect(mine.single.state, isNot(DownloadEntryState.finished));
        final files = await rig.downloads.store.files(mine.single.id);
        expect(files, hasLength(3));
        expect(
          files.where((f) => f.state == DownloadFileState.complete),
          isEmpty,
        );
      },
    )
    ..define('file {int} of the journey\'s download completes', (
      ctx,
      args,
    ) async {
      final j = _journey(ctx);
      await j.rig.completeFile(
        j.rig.downloads.entryIds.keys.single,
        (args.single! as int) - 1,
      );
    })
    ..define('the journey\'s download offers file {int} to play', (
      ctx,
      args,
    ) async {
      final rig = _journey(ctx).rig;
      expect(await rig.source.watchAvailableFiles(_book(ctx)).first, {
        for (var i = 0; i < (args.single! as int); i++) i,
      });
    })
    ..define('the user plays the journey\'s {string} from its first file', (
      ctx,
      args,
    ) async {
      await _play(ctx);
    })
    ..define('the user played the journey\'s {string} from its first file', (
      ctx,
      args,
    ) async {
      await _play(ctx);
    })
    ..define(
      'the journey\'s player plays file {int} of a download in progress',
      (ctx, args) {
        final state = _journey(ctx).rig.state;
        expect(state.status, PlaybackStatus.playing);
        expect(state.fileIndex, (args.single! as int) - 1);
        expect(state.downloading, isTrue);
      },
    )
    ..define('the journey\'s download of {string} is still in the queue', (
      ctx,
      args,
    ) async {
      final rig = _journey(ctx).rig;
      final entry = await rig.downloads.entryOf(args.single! as String);
      expect(entry.state, isNot(DownloadEntryState.finished));
      expect(await rig.downloads.store.findByBook(_book(ctx)), isNotNull);
    })
    ..define('no hand-off to the library was requested in the journey', (
      ctx,
      args,
    ) {
      expect(_journey(ctx).rig.service.calls, isEmpty);
    })
    ..define('the remaining files of the journey\'s download complete', (
      ctx,
      args,
    ) async {
      final j = _journey(ctx);
      final rig = j.rig;
      j.positionBeforeHandOff = rig.state.position;
      final title = rig.downloads.entryIds.keys.single;
      for (var i = 1; i < rig.state.timeline!.fileCount; i++) {
        await rig.completeFile(title, i);
      }
    })
    ..define(
      'the journey\'s library holds {string} once with the source {string} and its {int} files in order',
      (ctx, args) {
        final rig = _journey(ctx).rig;
        final call = rig.service.calls.single;
        expect(rig.service.books.keys, [_book(ctx)]);
        expect(call.bookId, _book(ctx));
        expect(call.title, args[0]);
        expect(call.sourceId, _Journey.idOf(args[1]! as String));
        expect(
          call.sourceUrl,
          pluginBookSourceUrl(
            _Journey.idOf(args[1]! as String),
            _Journey.detailsIdOf(args[1]! as String, args[0]! as String),
          ),
        );
        expect(call.files, hasLength(args[2]! as int));
        expect(rig.library.order, [_book(ctx)]);
      },
    )
    ..define('the journey\'s queue shows {string} as added to the library', (
      ctx,
      args,
    ) async {
      final entry = await _journey(ctx).rig.downloads
          .entryOf(args.single! as String);
      expect(entry.state, DownloadEntryState.finished);
    })
    ..define(
      'the journey\'s player goes on from the library copy at the same position',
      (ctx, args) async {
        final j = _journey(ctx);
        final rig = j.rig;
        expect(rig.results.single.switched, isTrue);
        expect(rig.state.status, PlaybackStatus.playing);
        expect(rig.state.position, j.positionBeforeHandOff);
        expect(rig.backend.sources.map((s) => s.location), [
          for (var i = 0; i < rig.state.timeline!.fileCount; i++)
            DownloadPlaybackRig.libraryFile(_book(ctx), i),
        ]);
        await rig.advance(const Duration(seconds: 1));
        expect(
          rig.state.position,
          j.positionBeforeHandOff! + const Duration(seconds: 1),
        );
      },
    )
    // Deferred to SRD-402: the journey through the app's own screens.
    ..define(
      'the host runs the journey with a fake credit plugin and the fake range server',
      (ctx, args) => _later('SRD-402', 'the host journey'),
    )
    ..define(
      'the journey passes with the book found, confirmed, downloaded, played while downloading and in the library',
      (ctx, args) => _later('SRD-402', 'the host journey result'),
    )
    ..define(
      'the owner runs the journey on the connected Android tablet',
      (ctx, args) => _later('SRD-402', 'the tablet journey'),
    )
    ..define(
      'the journey runs on an iOS simulator',
      (ctx, args) => _later('SRD-402', 'the simulator journey'),
    )
    ..define(
      'the run prints its passing result line',
      (ctx, args) => _later('SRD-402', 'the passing result line'),
    )
    // Deferred to SRD-403: the faults.
    ..define(
      'the process dies while the title downloads and the app launches again',
      (ctx, args) => _later('SRD-403', 'process kill'),
    )
    ..define(
      'the download goes on from its part file and the library ends with one book for the title',
      (ctx, args) => _later('SRD-403', 'resume without a duplicate'),
    )
    ..define(
      'a link of the title expires while it downloads',
      (ctx, args) => _later('SRD-403', 'link expiry'),
    )
    ..define(
      'the descriptor is refreshed, the download goes on and the library ends with one book for the title',
      (ctx, args) => _later('SRD-403', 'refresh without a duplicate'),
    )
    ..define(
      'Wi-Fi is lost while the title downloads and comes back',
      (ctx, args) => _later('SRD-403', 'Wi-Fi loss'),
    )
    ..define(
      'the entry waits and then goes on by itself and the library ends with one book for the title',
      (ctx, args) => _later('SRD-403', 'wait then go on'),
    )
    ..define(
      'the device runs out of space while the title downloads',
      (ctx, args) => _later('SRD-403', 'disk full'),
    )
    ..define(
      'the entry waits for storage, nothing is added to the library until it finishes and no credit is spent again',
      (ctx, args) => _later('SRD-403', 'wait for storage'),
    )
    ..define(
      'the plugin\'s sign-in has expired when a link must be refreshed',
      (ctx, args) => _later('SRD-403', 'sign-in expiry'),
    )
    ..define(
      'the entry shows the sign-in fix and goes on after sign-in, with no second spend and one library book for the title',
      (ctx, args) => _later('SRD-403', 'sign-in fix'),
    )
    // Deferred to SRD-404: the spending security.
    ..define(
      'every code path that can reach a plugin\'s acquire is exercised',
      (ctx, args) => _later('SRD-404', 'every spend path'),
    )
    ..define(
      'each of them needs a confirmation record and none calls acquire without one',
      (ctx, args) => _later('SRD-404', 'confirmation record'),
    )
    ..define(
      'hostile plugin fixtures answer searches, details, acquisitions and descriptors',
      (ctx, args) => _later('SRD-404', 'hostile fixtures'),
    )
    ..define(
      'other sources keep their results and other downloads keep their state and files',
      (ctx, args) => _later('SRD-404', 'isolation'),
    );
}

Future<void> _play(ScenarioContext ctx) async {
  final rig = _journey(ctx).rig;
  await rig.engine.load(_book(ctx));
  await rig.engine.seek(rig.state.timeline!.fileStart(0));
  await rig.engine.play();
  await rig.advance(const Duration(seconds: 5));
}
