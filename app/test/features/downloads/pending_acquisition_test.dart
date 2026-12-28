// Pending acquisitions in the Downloads tab (task SRD-334; book-acquisition
// spec "Pending acquisitions"): the list over the acquisition store, the
// checks (launch, connectivity, sign-in, by hand), the hand-off to the
// download step exactly once, and the "Waiting for confirmation" rows
// (sentences, actions, semantics, 200% text on a 320 pt phone, goldens).
// Regenerate the goldens from the `app/` directory with:
//   fvm flutter test --update-goldens test/features/downloads/pending_acquisition_test.dart
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_fix_actions.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_providers.dart';
import 'package:golpo/features/downloads/downloads_row_keys.dart';
import 'package:golpo/features/downloads/downloads_screen.dart';
import 'package:golpo/features/downloads/downloads_text.dart';
import 'package:golpo/features/downloads/pending_downloads_providers.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo_core/acquisition/testing.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/downloads_harness.dart';
import '../../support/search_a11y_harness.dart';
import '../../support/shell_harness.dart';
import '../../theme/font_loader.dart';

const _pluginId = 'mock-store';
const _pluginName = 'Mock Store';

/// One process of the app: the shared pending service, the download step and
/// the Downloads list, over an audit store that outlives it.
final class _Process {
  _Process(this.world) {
    pending = PendingAcquisitions(
      entitlement: world.entitlement,
      connectivity: world.connectivity,
      clock: world.clock,
      audit: world.audit,
    );
    enqueuer = AcquisitionEnqueuer(
      descriptors: world.descriptors,
      manager: world.sink,
      onEnqueued: pending.forget,
    );
    pending.downloads = enqueuer;
    list = PendingDownloads(
      audit: world.audit,
      pending: pending,
      clock: world.clock,
      isInstalled: (id) async => !world.removed.contains(id),
    );
  }

  final _World world;
  late final PendingAcquisitions pending;
  late final AcquisitionEnqueuer enqueuer;
  late final PendingDownloads list;

  void kill() {
    list.dispose();
    pending.dispose();
    enqueuer.dispose();
  }

  Future<PendingDownloadItem> only() async => (await list.list()).single;

  /// Lets timers and the checks they start finish.
  Future<void> pass(Duration d) async {
    for (var i = 0; i < d.inSeconds; i++) {
      world.clock.advance(const Duration(seconds: 1));
      for (var j = 0; j < 20; j++) {
        await Future<void>.delayed(Duration.zero);
      }
    }
  }
}

/// What a test scripts; [start] makes the process that dies and restarts.
final class _World {
  _World() {
    audit = InMemoryAcquisitionAuditStore(
      redact: (_, t) => t,
      newId: () => 'attempt-${++_n}',
      clock: clock.now,
    );
    entitlement = FakeEntitlementPort(
      (t) async => answers.isEmpty ? denied : answers.first,
    );
    descriptors = FakeDownloadDescriptorPort(
      (_) async => fetch ?? StartDescriptorFetched(_descriptor),
    );
  }

  int _n = 0;
  final clock = FakeClock(DateTime.utc(2026, 12, 22, 9));
  final connectivity = FakeConnectivity();
  final sink = FakeDownloadSink();
  final removed = <String>{};
  final acquire = FakeAcquirePort.answering(
    const AcquireNotSent('never-called'),
  );
  late final InMemoryAcquisitionAuditStore audit;
  late final FakeEntitlementPort entitlement;
  late final FakeDownloadDescriptorPort descriptors;

  /// What `getDownload` says now (the first entry); empty: not entitled.
  final answers = <EntitlementAnswer>[];
  static const denied = EntitlementDenied();
  static const verified = EntitlementVerified();

  /// What the download step's descriptor call answers; null: a good one.
  StartDescriptorResult? fetch;

  final _descriptor = DownloadDescriptor(
    files: [
      DownloadFile(
        url: Uri.https('files.example', '/book.mp3'),
        sizeBytes: 1000,
        mimeType: 'audio/mpeg',
      ),
    ],
  );

  _Process start() => _Process(this);

  /// A spend whose answer was `pending`.
  Future<AcquisitionAttempt> spend(String title, {String id = 'dracula'}) =>
      audit.start(
        pluginId: _pluginId,
        pluginName: _pluginName,
        sourceId: id,
        title: title,
        creditCost: 1,
      );

  Future<List<AcquisitionOutcome>> outcomes() async => [
    for (final a in await audit.list()) a.outcome,
  ];
}

void main() {
  setUpAll(loadGolpoFonts);

  group('the list', () {
    test('survives a restart: it comes from the store, oldest first', () async {
      final w = _World();
      await w.spend('Dracula');
      w.clock.advance(const Duration(minutes: 1));
      await w.spend('Emma', id: 'emma');
      final first = w.start();
      await first.list.recover();
      first.kill();

      final second = w.start();
      addTearDown(second.kill);
      final items = await second.list.list();
      expect([for (final i in items) i.bookTitle], ['Dracula', 'Emma']);
      expect(items.first.pluginName, _pluginName);
      expect(items.first.status, PendingStatus.waiting);
      // Nothing is watched until recovery runs: the row is already listed.
      expect(second.pending.watches, isEmpty);
      await second.list.recover();
      expect(second.pending.watches, hasLength(2));
      expect(w.acquire.calls, isEmpty);
    });

    test('a finished or cancelled attempt is not listed', () async {
      final w = _World();
      final done = await w.spend('Done');
      await w.audit.complete(done.id);
      final gone = await w.spend('Gone', id: 'gone');
      await w.audit.cancel(gone.id);
      final p = w.start();
      addTearDown(p.kill);
      expect(await p.list.list(), isEmpty);
    });
  });

  group('verification', () {
    test('verified: handed to the download step once, row gone', () async {
      final w = _World()..answers.add(_World.verified);
      await w.spend('Dracula');
      final p = w.start();
      addTearDown(p.kill);
      await p.list.recover();
      await p.pass(const Duration(seconds: 3));
      expect(w.sink.requests, hasLength(1));
      expect(w.sink.requests.single.title, 'Dracula');
      expect(await p.list.list(), isEmpty);
      expect(await w.outcomes(), [AcquisitionOutcome.completed]);
      // Later checks and triggers never hand it over again.
      await p.list.onOnline();
      await p.pass(const Duration(minutes: 3));
      expect(w.sink.requests, hasLength(1));
      expect(w.acquire.calls, isEmpty, reason: 'a spend is never repeated');
    });

    test('after a crash between the queue and the audit row, the restart '
        'does not queue the title twice', () async {
      final w = _World()..answers.add(_World.verified);
      await w.spend('Dracula');
      // The first process queued the title and died before the row closed.
      final first = w.start();
      await first.enqueuer.start(
        const PluginTitle(
          pluginId: _pluginId,
          pluginName: _pluginName,
          sourceId: 'dracula',
        ),
        bookTitle: 'Dracula',
      );
      first.kill();
      expect(w.sink.entries, hasLength(1));
      final second = w.start();
      addTearDown(second.kill);
      await second.list.recover();
      await second.pass(const Duration(seconds: 3));
      expect(w.sink.entries, hasLength(1));
      expect(await second.list.list(), isEmpty);
      expect(await w.outcomes(), [AcquisitionOutcome.completed]);
    });

    test('a download step that fails keeps the row for a retry after a '
        'restart', () async {
      final w = _World()
        ..answers.add(_World.verified)
        ..fetch = const StartDescriptorFailed('network');
      await w.spend('Dracula');
      final p = w.start();
      await p.list.recover();
      await p.pass(const Duration(seconds: 3));
      final item = await p.only();
      expect(item.status, PendingStatus.downloadWillRetry);
      expect(w.sink.requests, isEmpty);
      expect(await w.outcomes(), [AcquisitionOutcome.pending]);
      p.kill();

      w.fetch = null;
      final again = w.start();
      addTearDown(again.kill);
      await again.list.recover();
      await again.pass(const Duration(seconds: 3));
      expect(w.sink.requests, hasLength(1));
      expect(await again.list.list(), isEmpty);
      expect(await w.outcomes(), [AcquisitionOutcome.completed]);
    });

    test('still unknown: the row stays and the checks back off', () async {
      final w = _World()..answers.add(const EntitlementUnknown('network'));
      await w.spend('Dracula');
      final p = w.start();
      addTearDown(p.kill);
      await p.list.recover();
      await p.pass(const Duration(seconds: 10));
      expect((await p.only()).status, PendingStatus.unreachable);
      await p.pass(const Duration(minutes: 3));
      expect((await p.only()).status, PendingStatus.unreachable);
      // The schedule is 2, 6, 14, 30, 60, 90, 120 seconds: seven checks.
      expect(w.entitlement.calls, hasLength(pendingCheckOffsets().length));
      expect(w.sink.requests, isEmpty);
      expect(w.acquire.calls, isEmpty);
    });

    test('offline, then online: no call is made until the network '
        'returns', () async {
      final w = _World()..answers.add(_World.verified);
      w.connectivity.isOnline = false;
      await w.spend('Dracula');
      final p = w.start();
      addTearDown(p.kill);
      await p.list.recover();
      await p.pass(const Duration(seconds: 130));
      expect(w.entitlement.calls, isEmpty);
      expect((await p.only()).status, PendingStatus.offline);

      w.connectivity.isOnline = true;
      await p.list.onOnline();
      await p.pass(const Duration(seconds: 1));
      expect(w.entitlement.calls, hasLength(1));
      expect(w.sink.requests, hasLength(1));
      expect(await p.list.list(), isEmpty);
    });

    test(
      'signed out: asks for sign-in, and a sign-in checks at once',
      () async {
        final w = _World()
          ..answers.add(const EntitlementUnknown('auth-required'));
        await w.spend('Dracula');
        final p = w.start();
        addTearDown(p.kill);
        await p.list.recover();
        await p.pass(const Duration(seconds: 130));
        expect((await p.only()).status, PendingStatus.signInRequired);
        // Another plugin's sign-in changes nothing.
        final calls = w.entitlement.calls.length;
        await p.list.onSignedIn('another-plugin');
        expect(w.entitlement.calls, hasLength(calls));

        w.answers
          ..clear()
          ..add(_World.verified);
        await p.list.onSignedIn(_pluginId);
        await p.pass(const Duration(seconds: 1));
        expect(w.sink.requests, hasLength(1));
        expect(await p.list.list(), isEmpty);
      },
    );

    test('not owned: the row says so, Dismiss ends it as unverified without '
        'a refund', () async {
      final w = _World();
      await w.spend('Dracula');
      final p = w.start();
      addTearDown(p.kill);
      await p.list.recover();
      await p.pass(const Duration(seconds: 10));
      // Within the first two minutes a "no" is only "not yet".
      expect((await p.only()).status, PendingStatus.waiting);
      expect((await p.only()).canDismiss, isFalse);
      await p.pass(const Duration(seconds: 120));
      final item = await p.only();
      expect(item.status, PendingStatus.notOwned);
      expect(item.canDismiss, isTrue);

      final calls = w.entitlement.calls.length;
      await p.list.dismiss(item.attemptId);
      expect(await p.list.list(), isEmpty);
      final row = (await w.audit.list()).single;
      expect(row.outcome, AcquisitionOutcome.unverified);
      expect(row.errorCode, 'not-entitled');
      await p.pass(const Duration(minutes: 3));
      expect(w.entitlement.calls, hasLength(calls), reason: 'checks stopped');
      expect(w.sink.requests, isEmpty);
      expect(w.acquire.calls, isEmpty);
    });

    test('a removed plugin is never called; Dismiss records why', () async {
      final w = _World()..answers.add(_World.verified);
      w.removed.add(_pluginId);
      await w.spend('Dracula');
      final p = w.start();
      addTearDown(p.kill);
      await p.list.recover();
      await p.pass(const Duration(minutes: 3));
      final item = await p.only();
      expect(item.status, PendingStatus.pluginRemoved);
      expect(w.entitlement.calls, isEmpty);
      expect(item.canDismiss, isTrue);
      await p.list.dismiss(item.attemptId);
      expect((await w.audit.list()).single.errorCode, 'plugin-removed');
      expect(await p.list.list(), isEmpty);
    });
  });

  group('Check again', () {
    test('one check at a time, and not twice within ten seconds', () async {
      final w = _World();
      final hold = Completer<EntitlementAnswer>();
      var held = false;
      w.entitlement.handler = (t) {
        if (held) return hold.future;
        return Future.value(const EntitlementUnknown('network'));
      };
      await w.spend('Dracula');
      final p = w.start();
      addTearDown(p.kill);
      await p.list.recover();
      await p.pass(const Duration(seconds: 125));
      final id = (await p.only()).attemptId;
      expect((await p.only()).canCheckAgain, isTrue);
      w.clock.advance(pendingCheckAgainInterval);

      held = true;
      final calls = w.entitlement.calls.length;
      final first = p.list.checkAgain(id);
      final second = p.list.checkAgain(id);
      expect(await second, isFalse, reason: 'a double tap checks once');
      hold.complete(const EntitlementUnknown('network'));
      expect(await first, isTrue);
      expect(w.entitlement.calls, hasLength(calls + 1));

      // Too soon after the last check.
      held = false;
      expect(await p.list.checkAgain(id), isFalse);
      w.clock.advance(pendingCheckAgainInterval);
      expect(await p.list.checkAgain(id), isTrue);
      expect(w.entitlement.calls, hasLength(calls + 2));
      expect(w.acquire.calls, isEmpty);
    });

    test('verified by hand: handed over once even when tapped twice', () async {
      final w = _World();
      w.entitlement.handler = (t) async => w.answers.isEmpty
          ? const EntitlementUnknown('network')
          : w.answers.first;
      await w.spend('Dracula');
      final p = w.start();
      addTearDown(p.kill);
      await p.list.recover();
      await p.pass(const Duration(seconds: 125));
      final id = (await p.only()).attemptId;
      w.clock.advance(pendingCheckAgainInterval);
      w.answers.add(_World.verified);
      final taps = await Future.wait([
        p.list.checkAgain(id),
        p.list.checkAgain(id),
      ]);
      expect(taps.where((t) => t), hasLength(1));
      expect(w.sink.requests, hasLength(1));
      expect(w.sink.entries, hasLength(1));
    });
  });

  group('the rows', () {
    PendingDownloadItem pending(
      PendingStatus status, {
      String title = 'Dracula',
      String id = 'a1',
      bool checking = false,
    }) => PendingDownloadItem(
      attemptId: id,
      title: const PluginTitle(
        pluginId: _pluginId,
        pluginName: _pluginName,
        sourceId: 'dracula',
      ),
      bookTitle: title,
      startedAt: DateTime.utc(2026, 12, 22, 9),
      status: status,
      isChecking: checking,
    );

    final actions = _FakeActions();

    Future<void> open(
      WidgetTester tester,
      List<PendingDownloadItem> items, {
      bool dark = false,
      List<DownloadItemSpec> after = const [],
    }) async {
      tester.platformDispatcher.platformBrightnessTestValue = dark
          ? Brightness.dark
          : Brightness.light;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      recordAnnouncements(tester);
      final s = downloadsScenario;
      s.controller.set([
        for (final p in items)
          DownloadItem.waitingForConfirmation(p, now: s.clock.now()),
        for (final spec in after) spec(s),
      ]);
      await pumpGolpoApp(
        tester,
        location: AppRoutes.downloads,
        overrides: [
          downloadsControllerProvider.overrideWithValue(s.controller),
          downloadsClockProvider.overrideWithValue(s.clock),
          downloadsSignInProvider.overrideWithValue(s.signIn),
          pendingDownloadsActionsProvider.overrideWithValue(actions),
        ],
      );
    }

    setUp(actions.reset);

    testWidgets('shows title, plugin and what it waits for, above the '
        'queue', (tester) async {
      await open(
        tester,
        [pending(PendingStatus.waiting)],
        after: [(s) => s.item('Emma', percent: 10)],
      );
      expect(
        find.byKey(downloadSectionKey('Waiting for confirmation')),
        findsOneWidget,
      );
      expect(find.text('Dracula'), findsOneWidget);
      expect(find.text('Mock Store'), findsOneWidget);
      expect(find.text('Waiting for Mock Store to confirm'), findsOneWidget);
      final top = tester
          .getTopLeft(
            find.byKey(downloadSectionKey('Waiting for confirmation')),
          )
          .dy;
      final active = tester
          .getTopLeft(find.byKey(downloadSectionKey('Active')))
          .dy;
      expect(top, lessThan(active));
      // Nothing to press while the schedule runs.
      expect(find.text('Check again'), findsNothing);
      expect(find.text('Dismiss'), findsNothing);
    });

    const expected = {
      PendingStatus.waiting: ('Waiting for Mock Store to confirm', <String>[]),
      PendingStatus.stillWaiting: (
        'Mock Store has not confirmed yet. Nothing will be spent again.',
        ['Check again'],
      ),
      PendingStatus.offline: (
        'You are offline. Golpo will check again when you are back online.',
        ['Check again'],
      ),
      PendingStatus.signInRequired: (
        'Sign in to Mock Store to finish checking this title.',
        ['Sign in'],
      ),
      PendingStatus.unreachable: (
        'Could not reach Mock Store. Golpo will try again.',
        ['Check again'],
      ),
      PendingStatus.notOwned: (
        'Mock Store says this title is not on your account. Check your '
            'credit with Mock Store. Nothing will be spent again.',
        ['Check again', 'Dismiss'],
      ),
      PendingStatus.pluginRemoved: (
        'Mock Store was removed, so this cannot be checked. Reinstall it '
            'to check again, or dismiss.',
        ['Dismiss'],
      ),
      PendingStatus.adding: ('Confirmed. Adding to downloads.', <String>[]),
      PendingStatus.downloadWillRetry: (
        'This book is available. The download will retry.',
        ['Download now'],
      ),
      PendingStatus.rejected: (
        'This download is not valid and was not added.',
        <String>[],
      ),
    };
    for (final entry in expected.entries) {
      testWidgets('${entry.key.name}: its sentence and its actions', (
        tester,
      ) async {
        final (sentence, buttons) = entry.value;
        final handle = tester.ensureSemantics();
        await open(tester, [pending(entry.key)]);
        expect(find.text(sentence), findsOneWidget);
        for (final b in ['Check again', 'Dismiss', 'Sign in', 'Download now']) {
          expect(
            find.text(b),
            buttons.contains(b) ? findsOneWidget : findsNothing,
            reason: b,
          );
          if (buttons.contains(b)) {
            expect(find.bySemanticsLabel('$b Dracula'), findsOneWidget);
          }
        }
        handle.dispose();
      });
    }

    testWidgets('Check again runs once for a double tap and says when it '
        'was too soon', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester, [pending(PendingStatus.stillWaiting)]);
      final button = find.byKey(
        downloadControlKey('pending:a1', 'check-again'),
      );
      actions.hold = Completer<void>();
      await tester.tap(button);
      await tester.tap(button, warnIfMissed: false);
      await tester.pump();
      expect(actions.calls, ['check:a1']);
      actions.hold!.complete();
      await tester.pump();
      // The next press is "too soon": said once, politely.
      actions.hold = null;
      actions.checkResult = false;
      await tester.tap(button);
      await tester.pump();
      expect(
        searchA11y.said.map((e) => e.$1),
        contains(DownloadsText.checkedJustNow),
      );
      handle.dispose();
    });

    testWidgets('Dismiss is announced once and calls the action', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await open(tester, [pending(PendingStatus.notOwned)]);
      await tester.tap(find.byKey(downloadControlKey('pending:a1', 'dismiss')));
      await tester.pump();
      expect(actions.calls, ['dismiss:a1']);
      expect(
        searchA11y.said.where((e) => e.$1 == 'Dracula dismissed'),
        hasLength(1),
      );
      handle.dispose();
    });

    testWidgets('reads as one sentence', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester, [pending(PendingStatus.waiting)]);
      final node = tester.getSemantics(
        find.byKey(downloadRowKey('pending:a1')),
      );
      final said = _spoken(node);
      expect(
        said,
        contains(
          'Dracula, waiting for confirmation, '
          'Waiting for Mock Store to confirm',
        ),
      );
      handle.dispose();
    });

    testWidgets('a change of status is announced once, the first list is '
        'silent', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester, [pending(PendingStatus.waiting)]);
      expect(searchA11y.said, isEmpty);
      final s = downloadsScenario;
      s.controller.set([
        DownloadItem.waitingForConfirmation(
          pending(PendingStatus.stillWaiting),
          now: s.clock.now(),
        ),
      ]);
      await tester.pump();
      await tester.pump();
      // The same list again says nothing more.
      s.controller.set([
        DownloadItem.waitingForConfirmation(
          pending(PendingStatus.stillWaiting),
          now: s.clock.now(),
        ),
      ]);
      await tester.pump();
      expect(searchA11y.said, hasLength(1));
      expect(
        searchA11y.said.single.$1,
        startsWith('Dracula, waiting for confirmation. Mock Store has not'),
      );
      handle.dispose();
    });

    for (final (theme, dark) in const [('dark', true), ('light', false)]) {
      testWidgets('200% text on a 320 pt phone, $theme', tags: ['golden'], (
        tester,
      ) async {
        useDevice(tester, phone, textScale: 2, size: const Size(320, 1800));
        await open(
          tester,
          [
            pending(PendingStatus.waiting),
            pending(
              PendingStatus.notOwned,
              title:
                  'Frankenstein; or, The '
                  'Modern Prometheus',
              id: 'a2',
            ),
            pending(PendingStatus.signInRequired, title: 'Emma', id: 'a3'),
          ],
          dark: dark,
          after: [(s) => s.item('Walden', percent: 10)],
        );
        final handle = tester.ensureSemantics();
        try {
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          for (final node
              in tester.semantics.simulatedAccessibilityTraversal()) {
            expect(
              node.getSemanticsData().flagsCollection.isLiveRegion,
              isFalse,
            );
          }
          await expectLater(
            find.byType(MaterialApp).first,
            matchesGoldenFile('goldens/pending_waiting_$theme.png'),
          );
        } finally {
          handle.dispose();
        }
      });
    }
  });
}

/// The row actions, recorded.
final class _FakeActions implements PendingDownloadsActions {
  final calls = <String>[];
  Completer<void>? hold;
  bool checkResult = true;

  void reset() {
    calls.clear();
    hold = null;
    checkResult = true;
  }

  @override
  Future<bool> checkAgain(String attemptId) async {
    calls.add('check:$attemptId');
    await hold?.future;
    return checkResult;
  }

  @override
  Future<void> dismiss(String attemptId) async {
    calls.add('dismiss:$attemptId');
  }

  @override
  Future<void> downloadNow(PendingDownloadItem item) async {
    calls.add('download-now:${item.attemptId}');
  }
}

String _spoken(SemanticsNode node) {
  final buffer = StringBuffer();
  void walk(SemanticsNode n) {
    final data = n.getSemanticsData();
    buffer
      ..write(data.label)
      ..write(', ')
      ..write(data.value)
      ..write(' ');
    n.visitChildren((c) {
      walk(c);
      return true;
    });
  }

  walk(node);
  return buffer.toString();
}
