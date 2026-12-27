/// The behaviour half of "No spend path skips the confirmation" (task 4.4 of
/// add-search-and-downloads): one walk per code path of the app that ends at,
/// or passes near, a credit spend. Real search coordinator, acquisition
/// controller, pending checks and download step over one fake store; the
/// store writes down what the audit held when its `acquire` was called.
///
/// The paths around the download queue (a link refresh, a transfer the native
/// engine finished, a relaunch) make plugin calls through the plugin host
/// only, so they are walked with real plugins in
/// `packages/golpo_plugin_host/test/security/spend_and_isolation_test.dart`.
library;

import 'dart:async';

import 'package:golpo_core/acquisition/testing.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:test/test.dart';

import 'download_manager_rig.dart';
import 'search_fakes.dart';

/// The store plugin and its title.
const spendTitle = PluginTitle(
  pluginId: 'test.store.a',
  pluginName: 'Mock Store',
  sourceId: 'dracula',
);

/// One `acquire` call as the store saw it.
typedef SeenSpend = ({FakeAcquireCall call, List<AcquisitionAttempt> records});

/// One title, its store and the app parts that touch it. [restart] drops
/// everything the process held in memory and keeps the audit store.
final class SpendWorld {
  SpendWorld() {
    acquirer = FakeAcquirePort((call) async {
      spends.add((call: call, records: await audit.list()));
      return answer(call);
    }, generations: generations);
    _start();
  }

  final clock = FakeClock(DateTime.utc(2026, 12, 27, 12));
  final connectivity = FakeConnectivity();
  final sink = FakeDownloadSink();
  final generations = FakePluginGenerations();
  late final audit = InMemoryAcquisitionAuditStore(
    redact: (_, text) => text,
    newId: () => 'attempt-${++_ids}',
    clock: clock.now,
  );

  /// What the store answers.
  FutureOr<AcquireAnswer> Function(FakeAcquireCall call) answer = (_) =>
      const AcquireAccepted(pending: false);
  EntitlementAnswer entitled = const EntitlementVerified();
  StartDescriptorResult descriptor = StartDescriptorFetched(
    DownloadManagerRig.descriptor(),
  );
  AcquisitionDetails details = const AcquisitionDetails(
    title: 'Dracula',
    methods: ['credit'],
    credits: 1,
  );
  AcquisitionAccount account = const AcquisitionAccount.signedIn(balance: 9);

  late final FakeAcquirePort acquirer;
  late AcquisitionController controller;
  late PendingAcquisitions pending;
  late AcquisitionEnqueuer downloads;

  /// Every `acquire` call that reached the store.
  final spends = <SeenSpend>[];

  /// Every token minted, one per confirmation the user gave.
  final minted = <String>[];
  var _ids = 0;

  void _start() {
    final entitlement = FakeEntitlementPort((_) async => entitled);
    pending = PendingAcquisitions(
      entitlement: entitlement,
      connectivity: connectivity,
      clock: clock,
      audit: audit,
    );
    downloads = AcquisitionEnqueuer(
      descriptors: FakeDownloadDescriptorPort((_) async => descriptor),
      manager: sink,
      onEnqueued: pending.forget,
      clock: clock,
    );
    pending.downloads = downloads;
    controller = open();
    addTearDown(pending.dispose);
    addTearDown(downloads.dispose);
  }

  /// A book page for [title].
  AcquisitionController open([PluginTitle title = spendTitle]) {
    final page = AcquisitionController(
      generations: generations,
      title: title,
      header: const AcquisitionHeader(title: 'Dracula'),
      details: FakeDetailsPort((_, _) async => details),
      account: FakeAccountPort(
        (_, _) async =>
            AccountSnapshot(account: account, updatedAt: clock.now()),
      ),
      library: FakeLibraryLookup(),
      connectivity: connectivity,
      clock: clock,
      audit: audit,
      acquirer: acquirer,
      entitlement: FakeEntitlementPort((_) async => entitled),
      pending: pending,
      signIn: FakeSignInPort((_) async {
        account = const AcquisitionAccount.signedIn(balance: 9);
        return const SignInSucceeded();
      }),
      downloads: downloads,
      newToken: () {
        final token = secureConfirmationToken();
        minted.add(token);
        return token;
      },
    );
    addTearDown(page.dispose);
    return page;
  }

  /// The process dies (nothing gets to tidy up: the old page is only left
  /// behind) and the app starts again on the same title.
  Future<void> restart() async {
    downloads.dispose();
    pending.dispose();
    await pumpEventQueue();
    _start();
    await controller.load();
  }

  /// Taps "Use N credits": the sheet shows, nothing was sent for it.
  Future<void> tapUseCredits() async {
    if (controller.state is AcquisitionLoading) await controller.load();
    final before = spends.length;
    expect(await controller.tapPrimaryAction(), ActionGate.confirm);
    expect(controller.state, isA<AcquisitionConfirming>());
    expect(spends, hasLength(before));
  }

  /// The user's tap on Confirm, and the spend.
  Future<void> confirmAndSpend() async {
    await controller.acquire((await controller.confirm())!);
    await pumpEventQueue();
  }

  /// Every rule of the spec that holds whatever path was walked.
  void checkConfirmed({required int spent}) {
    expect(spends, hasLength(spent));
    expect(spends.length, lessThanOrEqualTo(minted.length));
    final tokens = [for (final s in spends) s.call.token];
    expect(tokens.toSet(), hasLength(tokens.length), reason: 'never reused');
    expect(minted, containsAll(tokens));
    for (final (:call, :records) in spends) {
      // The record of this very confirmation was there before the call.
      final open = [
        for (final r in records)
          if (r.outcome == AcquisitionOutcome.pending) r,
      ];
      expect(open, hasLength(1));
      expect(open.single.pluginId, call.title.pluginId);
      expect(open.single.sourceId, call.title.sourceId);
      expect(open.single.creditCost, call.credits);
      expect(open.single.confirmationKind, 'sheet');
    }
  }
}

/// One path and how many spends the user confirmed on it.
typedef SpendPath = ({
  String name,
  int confirmed,
  Future<void> Function(SpendWorld w) walk,
});

const _refused = AcquireRejected('rate-limited');
const _timedOut = AcquireNoAnswer('plugin-fault', reason: 'timeout');

/// Every path of the core that ends at, or passes near, a spend.
final List<SpendPath> spendPaths = [
  (name: 'a tap on a search row', confirmed: 0, walk: _searchRow),
  (
    name: 'the book page',
    confirmed: 1,
    walk: (w) async {
      await w.tapUseCredits();
      await w.confirmAndSpend();
    },
  ),
  (
    name: 'the book page, cancelled',
    confirmed: 0,
    walk: (w) async {
      await w.tapUseCredits();
      await w.controller.cancelConfirmation();
      expect(await w.controller.confirm(), isNull);
    },
  ),
  (
    name: 'two taps on Use credits and on Confirm',
    confirmed: 1,
    walk: (w) async {
      await w.controller.load();
      await Future.wait([
        w.controller.tapPrimaryAction(),
        w.controller.tapPrimaryAction(),
      ]);
      final approvals = await Future.wait([
        w.controller.confirm(),
        w.controller.confirm(),
      ]);
      final approval = approvals.nonNulls.single;
      await Future.wait([
        w.controller.acquire(approval),
        w.controller.acquire(approval),
      ]);
    },
  ),
  for (final (name, answer) in [
    ('Try again after a refusal', _refused),
    ('Try again after a lost answer', _timedOut),
  ])
    (
      name: name,
      confirmed: 2,
      walk: (w) async {
        w.answer = (_) => answer;
        await w.tapUseCredits();
        await w.confirmAndSpend();
        await w.controller.retry();
        expect(w.controller.state, isA<AcquisitionConfirming>());
        expect(w.spends, hasLength(1), reason: 'the retry only asks');
        await w.confirmAndSpend();
      },
    ),
  (
    name: 'a pending spend, checked for two minutes and after a restart',
    confirmed: 1,
    walk: (w) async {
      w
        ..answer = ((_) => const AcquireAccepted(pending: true))
        ..entitled = const EntitlementDenied();
      await w.tapUseCredits();
      await w.confirmAndSpend();
      await advanceGradually(w.clock, pendingCap);
      await w.controller.checkAgain();
      await w.restart();
      expect(await w.controller.tapPrimaryAction(), ActionGate.unavailable);
      await advanceGradually(w.clock, pendingCap);
      w.entitled = const EntitlementVerified();
      await w.controller.checkAgain();
      await pumpEventQueue();
      expect(w.sink.requests, hasLength(1), reason: 'downloaded, not bought');
    },
  ),
  (
    name: 'a restart between Confirm and the call',
    confirmed: 0,
    walk: (w) async {
      w.entitled = const EntitlementDenied();
      await w.tapUseCredits();
      final old = (await w.controller.confirm())!;
      await w.restart();
      await w.controller.acquire(old);
      await w.controller.load();
      await w.controller.retry();
    },
  ),
  (
    name: 'signing in from the book page',
    confirmed: 0,
    walk: (w) async {
      w.account = const AcquisitionAccount.signedOut();
      await w.controller.load();
      await w.controller.startSignIn();
      await pumpEventQueue();
      expect(w.controller.state, isA<AcquisitionReady>());
    },
  ),
  (
    name: 'the session is lost during the spend, then signed in again',
    confirmed: 1,
    walk: (w) async {
      w.answer = (_) => const AcquireRejected('auth-required');
      await w.tapUseCredits();
      await w.confirmAndSpend();
      await w.controller.startSignIn();
      await pumpEventQueue();
    },
  ),
  (
    name: 'Download, and Download again after it failed',
    confirmed: 1,
    walk: (w) async {
      w.descriptor = const StartDescriptorFailed('network');
      await w.tapUseCredits();
      await w.confirmAndSpend();
      expect(w.sink.requests, isEmpty);
      w.descriptor = StartDescriptorFetched(DownloadManagerRig.descriptor());
      await w.controller.startDownload();
      expect(w.sink.requests, hasLength(1));
    },
  ),
  (
    name: 'a free title',
    confirmed: 0,
    walk: (w) async {
      w.details = const AcquisitionDetails(methods: ['free']);
      await w.controller.load();
      expect(await w.controller.tapPrimaryAction(), ActionGate.proceed);
      await w.controller.startDownload();
      expect(w.sink.requests, hasLength(1));
    },
  ),
];

/// A search finds the title for 1 credit and the row opens the book page.
Future<void> _searchRow(SpendWorld w) async {
  final source = SearchSource.plugin(
    id: spendTitle.pluginId,
    displayName: spendTitle.pluginName,
  );
  final coordinator = SearchCoordinator(
    clock: w.clock,
    candidates: () => [
      SearchCandidate.plugin(
        FakeSearcher(
          source,
          clock: w.clock,
          items: (_, _) => [
            SearchResultVm(
              source: source,
              itemId: spendTitle.sourceId,
              title: 'Dracula',
              badge: SearchBadge.credit(1),
            ),
          ],
        ),
        enabled: true,
        capabilities: const {PluginCapability.search},
      ),
    ],
  );
  addTearDown(coordinator.dispose);
  final query = QueryController(
    clock: w.clock,
    listener: coordinator.onQueryEvent,
  );
  addTearDown(query.dispose);
  query.submit('dracula');
  await advanceGradually(w.clock, const Duration(seconds: 1));
  expect(coordinator.state.stateOf(source.id)!.results, hasLength(1));
  await w.controller.load();
}
