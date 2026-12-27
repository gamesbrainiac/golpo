/// Hostile plugins beside honest ones in the core (task 4.4 of
/// add-search-and-downloads; "Hostile plugin fixtures cannot affect other
/// sources or downloads"): while every hostile plugin hangs, throws, floods or
/// answers with another plugin's ids, an honest source searches, an honest
/// title is bought and an honest title downloads. The same with real plugin
/// code in a real sandbox is
/// `packages/golpo_plugin_host/test/security/spend_and_isolation_test.dart`.
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import 'download_manager_rig.dart';
import 'search_fakes.dart';
import 'spend_path_world.dart';

const _honest = SearchSource.plugin(id: 'honest.store', displayName: 'Honest');

/// The download title of the honest plugin and those of the hostile ones.
const _good = 'Good book';

final class HostileNeighboursWorld {
  HostileNeighboursWorld() : downloads = DownloadManagerRig() {
    addTearDown(downloads.close);
  }

  final DownloadManagerRig downloads;
  final spender = SpendWorld();
  late SearchCoordinator search;
  late List<String> _goodRows;
  final _hung = Completer<AcquireAnswer>();

  /// Lets every hostile plugin act on searches, details and acquisitions,
  /// and descriptors, with the honest work in progress.
  Future<void> attack() async {
    await _startDownload();
    await _searches();
    await _spends();
    await _descriptors();
  }

  // Searches ---------------------------------------------------------------

  Future<void> _searches() async {
    final clock = downloads.clock;
    SearchSource named(String id) =>
        SearchSource.plugin(id: 'hostile.$id', displayName: id);
    PluginBookItem item(String id) => PluginBookItem(
      id: id,
      title: 'Dracula',
      authors: const ['A'],
      availability: const FreeAvailability(),
    );
    final hostile = <SourceSearcher>[
      for (final behaviour in [
        FakeBehaviour.throwSync,
        FakeBehaviour.never,
        FakeBehaviour.reject,
      ])
        FakeSearcher(named(behaviour.name), clock: clock, behaviour: behaviour),
      // The honest plugin's ids, and far more rows than a page holds.
      PluginBackedSearcher(
        named('impostor'),
        clock: clock,
        answer: (_) => PluginSearchPageAnswer(
          PluginSearchPage(
            items: [
              item('good-1'),
              for (var i = 0; i < 400; i++) item('flood-$i'),
            ],
          ),
        ),
      ),
    ];
    final honest = FakeSearcher(
      _honest,
      clock: clock,
      latency: const Duration(milliseconds: 400),
      items: (self, _) => [
        for (final id in ['good-1', 'good-2'])
          SearchResultVm(source: self.source, itemId: id, title: 'Dracula'),
      ],
    );
    search = SearchCoordinator(
      clock: clock,
      candidates: () => [
        // Hostile ones first, so the honest one is the last to start.
        for (final s in [...hostile, honest])
          SearchCandidate.plugin(
            s,
            enabled: true,
            capabilities: const {PluginCapability.search},
          ),
      ],
    );
    addTearDown(search.dispose);
    final query = QueryController(clock: clock, listener: search.onQueryEvent);
    addTearDown(query.dispose);
    query.submit('dracula');
    await advanceGradually(clock, const Duration(seconds: 1));
    // In time, while one source still hangs.
    expect(
      search.state.stateOf('hostile.never')!.status,
      SourceStatus.searching,
    );
    _goodRows = _rowsOf(_honest.id);
    expect(_goodRows, ['good-1', 'good-2']);
    await advanceGradually(clock, searchSourceDeadline);
  }

  List<String> _rowsOf(String id) => [
    for (final r in search.state.stateOf(id)!.results) r.itemId,
  ];

  // Details and acquisitions -------------------------------------------------

  Future<void> _spends() async {
    spender.answer = (call) => switch (call.title.pluginId) {
      'hostile.hangs' => _hung.future,
      'hostile.throws' => throw StateError('acquire threw'),
      // Claims the title is owned; `getDownload` says otherwise.
      'hostile.lies' => const AcquireAccepted(pending: false),
      _ => const AcquireAccepted(pending: false),
    };
    for (final id in ['hostile.hangs', 'hostile.throws', 'hostile.lies']) {
      // The honest title's own source id, in a hostile plugin.
      final page = spender.open(
        PluginTitle(
          pluginId: id,
          pluginName: id,
          sourceId: spendTitle.sourceId,
        ),
      );
      await page.load();
      expect(await page.tapPrimaryAction(), ActionGate.confirm);
      final approval = (await page.confirm())!;
      unawaited(page.acquire(approval));
      await pumpEventQueue();
    }
  }

  // Descriptors ----------------------------------------------------------------

  Future<void> _startDownload() async {
    await downloads.enqueue(_good, files: 2, pluginId: _honest.id);
    downloads.engine.progress(downloads.transferOf(_good, 0), 400);
    await downloads.settle();
  }

  Future<void> _descriptors() async {
    final source = downloads.refreshSource;
    final answers = <String, void Function()>{
      'throws': () => source.throws = StateError('getDownload threw'),
      'floods': () => source.answer(
        DownloadManagerRig.descriptor(
          files: ContractLimits.maxDownloadFiles + 1,
        ),
      ),
      // The honest title's own files.
      'impostor': () =>
          source.answer(DownloadManagerRig.descriptor(slug: _good)),
      'hangs': () => source.gate = Completer(),
    };
    final before = await _goodDownload();
    for (final MapEntry(key: name, value: misbehave) in answers.entries) {
      source.throws = null;
      await downloads.enqueue(name, pluginId: 'hostile.$name');
      misbehave();
      // Its link is refused, so the manager asks the plugin again.
      downloads.engine.fail(
        downloads.transferOf(name, 0),
        TransferFailureKind.linkRejected,
      );
      await pumpEventQueue();
      expect(await _goodDownload(), before, reason: '$name touched it');
      if (name != 'hangs') await downloads.manager.pause(downloads.idOf(name));
    }
  }

  Future<List<String>> _goodDownload() async => [
    for (final row in await downloads.snapshot())
      if (row.startsWith(downloads.idOf(_good))) row,
  ];

  // What is left --------------------------------------------------------------

  /// The honest search kept its rows, the honest spend is one confirmed
  /// call, and the honest download goes on to the library.
  Future<void> checkUnharmed() async {
    expect(_rowsOf(_honest.id), _goodRows);
    expect(_rowsOf('hostile.impostor'), hasLength(searchPageLimit));
    for (final (id, status) in [
      ('hostile.throwSync', SourceStatus.failed),
      ('hostile.reject', SourceStatus.failed),
      ('hostile.never', SourceStatus.timedOut),
    ]) {
      expect(search.state.stateOf(id)!.status, status, reason: id);
    }

    // The hung call of the hostile plugin is still open.
    final hostileCalls = spender.spends.length;
    expect(hostileCalls, 3, reason: 'one per confirmation');
    await spender.tapUseCredits();
    await spender.confirmAndSpend();
    expect(spender.spends, hasLength(hostileCalls + 1));
    expect(spender.spends.last.call.title, spendTitle);
    final mine = await spender.audit.list(pluginId: spendTitle.pluginId);
    expect(mine.single.outcome, AcquisitionOutcome.completed);

    final engine = downloads.engine;
    expect(engine.cancelled, isNot(contains(downloads.transferOf(_good, 0))));
    expect(engine.paused, isNot(contains(downloads.transferOf(_good, 0))));
    for (final file in [0, 1]) {
      engine.complete(downloads.transferOf(_good, file));
      await pumpEventQueue(times: 100);
    }
    expect((await downloads.entryOf(_good)).state, DownloadEntryState.finished);
    final handedOver = downloads.audiobooks.requests.single;
    expect(handedOver.entry.id, downloads.idOf(_good));
    downloads.refreshSource.gate?.complete();
    await downloads.settle();
  }
}
