// Three gaps the DBR-704 agent named in the preparing download, checked at
// the book screen's controller over the real queue (add-librivox-debrid task
// 7.5, design D15): (a) the plugin book page after a restart while the
// download is still preparing, (b) a "taking longer than usual" outcome that
// stays after the entry moved on.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:golpo_core/acquisition/testing.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:test/test.dart';

import '../support/download_manager_rig.dart';
import '../support/prepare_world.dart';

void main() {
  late PrepareWorld w;

  setUp(() {
    w = PrepareWorld('LibriVox');
    addTearDown(w.close);
  });

  AcquisitionController openScreen(AcquisitionEnqueuer d) {
    final controller = _controller(w.title, w.clock, d);
    addTearDown(controller.dispose);
    return controller;
  }

  group('(a) the book page after a restart', () {
    setUp(() async {
      unawaited(w.start());
      await w.pump();
    });

    test(
      'opened after the queue was read: Preparing, and Cancel works',
      () async {
        await w.restartProcess(after: const Duration(minutes: 2));
        final controller = openScreen(w.enqueuer);
        await controller.load();
        await pumpEventQueue();
        expect(
          controller.state,
          isA<AcquisitionDownload>().having(
            (s) => s.outcome,
            'outcome',
            isA<DownloadPreparing>(),
          ),
        );
        expect(controller.cancelPreparing(), isTrue);
        await w.pump();
        expect(await w.entry(), isNull);
        await pumpEventQueue();
        expect(controller.state, isA<AcquisitionEntitled>());
      },
    );

    test('opened before the queue was read: it turns to Preparing', () async {
      late AcquisitionController controller;
      await w.restartProcess(
        beforeResume: (e) async {
          controller = openScreen(e);
          await controller.load();
          expect(controller.state, isA<AcquisitionReady>());
        },
      );
      await pumpEventQueue();
      expect(
        controller.state,
        isA<AcquisitionDownload>().having(
          (s) => s.outcome,
          'outcome',
          isA<DownloadPreparing>(),
        ),
      );
    });

    test('the descriptor arrives after the restart: the page leaves '
        'Preparing', () async {
      await w.restartProcess();
      final controller = openScreen(w.enqueuer);
      await controller.load();
      await pumpEventQueue();
      expect(controller.state, isA<AcquisitionDownload>());
      w.answer = StartDescriptorFetched(
        DownloadManagerRig.descriptor(sizes: [1000]),
      );
      await w.pass(const Duration(seconds: 40));
      expect(
        controller.state,
        isA<AcquisitionDownload>().having(
          (s) => s.outcome,
          'outcome',
          isA<DownloadStarted>(),
        ),
      );
    });
  });

  group('(b) "taking longer" after the entry moved on', () {
    Future<AcquisitionController> tooLong() async {
      unawaited(w.start());
      await w.pump();
      final controller = openScreen(w.enqueuer);
      await controller.load();
      unawaited(controller.startDownload());
      await w.pass(
        const Duration(minutes: 31),
        step: const Duration(seconds: 120),
      );
      expect(
        controller.state,
        isA<AcquisitionDownload>().having(
          (s) => s.outcome,
          'outcome',
          isA<DownloadPrepareTooLong>(),
        ),
      );
      return controller;
    }

    test('Remove in the Downloads tab: Download is offered again', () async {
      final controller = await tooLong();
      final entry = await w.requireEntry();
      expect(await w.manager.cancel(entry.id), isA<ControlDone>());
      await w.pump();
      expect(await w.entry(), isNull);
      expect(w.enqueuer.statusOf(w.title), isNull);
      expect(controller.state, isA<AcquisitionEntitled>());
    });

    test('Try again in the Downloads tab: Preparing again', () async {
      final controller = await tooLong();
      final entry = await w.requireEntry();
      expect(await w.manager.retry(entry.id), isA<ControlDone>());
      await w.pump();
      expect(
        controller.state,
        isA<AcquisitionDownload>().having(
          (s) => s.outcome,
          'outcome',
          isA<DownloadPreparing>(),
        ),
      );
    });

    test(
      'the page opened later does not show it for a removed entry',
      () async {
        await tooLong();
        final entry = await w.requireEntry();
        await w.manager.cancel(entry.id);
        await w.pump();
        final later = openScreen(w.enqueuer);
        await later.load();
        expect(later.state, isA<AcquisitionReady>());
      },
    );
  });
}

/// The book screen's controller of a free title (LibriVox has no account).
AcquisitionController _controller(
  PluginTitle title,
  FakeClock clock,
  DownloadStarter downloads,
) {
  final audit = InMemoryAcquisitionAuditStore(
    redact: (_, text) => text,
    newId: () => 'attempt-1',
    clock: clock.now,
  );
  final entitlement = FakeEntitlementPort(
    (_) async => const EntitlementVerified(),
  );
  return AcquisitionController(
    generations: FakePluginGenerations(),
    title: title,
    header: const AcquisitionHeader(title: 'Beacon Second Reader'),
    details: FakeDetailsPort.returning(
      const AcquisitionDetails(methods: ['free']),
    ),
    account: FakeAccountPort.returning(
      AccountSnapshot(
        account: const AcquisitionAccount.none(),
        updatedAt: clock.now(),
      ),
    ),
    library: FakeLibraryLookup(),
    connectivity: FakeConnectivity(),
    clock: clock,
    audit: audit,
    acquirer: FakeAcquirePort.answering(const AcquireAccepted(pending: false)),
    entitlement: entitlement,
    pending: PendingAcquisitions(
      entitlement: entitlement,
      connectivity: FakeConnectivity(),
      clock: clock,
      audit: audit,
    ),
    signIn: FakeSignInPort(),
    downloads: downloads,
  );
}
