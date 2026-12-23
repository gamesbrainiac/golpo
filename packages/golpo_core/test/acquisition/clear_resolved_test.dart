// Clear acquisition history (add-search-and-downloads, task 2.17; owner
// decision 2026-12-23 in openspec/config.yaml): clearResolved deletes only
// the RESOLVED records (completed, failed, cancelled), for every plugin
// including removed ones, in one transaction. Unresolved records (pending,
// unknown, unverified) stay: they block a second spend and list paid
// downloads still in progress.
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/acquisition/testing.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:test/test.dart';

String _redact(String pluginId, String text) => text;

void main() {
  late LibraryDatabase db;
  late DriftAcquisitionAuditStore store;
  var ids = 0;

  setUp(() {
    db = LibraryDatabase(NativeDatabase.memory());
    store = DriftAcquisitionAuditStore(
      db,
      redact: _redact,
      newId: () => 'attempt-${++ids}',
    );
  });

  tearDown(() => db.close());

  /// One record of [outcome] for [pluginId] ([pluginName] is copied in).
  Future<String> record(
    String pluginId,
    String pluginName,
    String sourceId,
    AcquisitionOutcome outcome,
  ) async {
    final attempt = await store.start(
      pluginId: pluginId,
      pluginName: pluginName,
      sourceId: sourceId,
      title: 'Title $sourceId',
      creditCost: 1,
    );
    if (outcome != AcquisitionOutcome.pending) {
      await store.resolve(attempt.id, outcome, errorCode: 'code');
    }
    return attempt.id;
  }

  Future<Set<AcquisitionOutcome>> remaining() async => {
    for (final a in await store.list()) a.outcome,
  };

  test('deletes resolved records of every plugin, removed ones included, '
      'and keeps the unresolved ones', () async {
    await record('mock-store', 'Mock Store', 'a', AcquisitionOutcome.completed);
    await record('mock-store', 'Mock Store', 'b', AcquisitionOutcome.failed);
    await record('mock-store', 'Mock Store', 'c', AcquisitionOutcome.pending);
    await record('quiet', 'Quiet Search', 'd', AcquisitionOutcome.cancelled);
    await record('quiet', 'Quiet Search', 'e', AcquisitionOutcome.unknown);
    await record('old-reader', 'Old Reader', 'f', AcquisitionOutcome.completed);
    await record(
      'old-reader',
      'Old Reader',
      'g',
      AcquisitionOutcome.unverified,
    );

    final count = await store.clearResolved();

    expect(count.deleted, 4);
    expect(count.kept, 3);
    expect(await remaining(), {
      AcquisitionOutcome.pending,
      AcquisitionOutcome.unknown,
      AcquisitionOutcome.unverified,
    });
    expect((await store.list()).map((a) => a.sourceId).toSet(), {
      'c',
      'e',
      'g',
    });
  });

  test('every outcome is classified: exactly completed, failed and '
      'cancelled are resolved', () async {
    for (final outcome in AcquisitionOutcome.values) {
      if (outcome == AcquisitionOutcome.pending) continue;
      expect(
        isFinalAcquisitionOutcome(outcome),
        {
          AcquisitionOutcome.completed,
          AcquisitionOutcome.failed,
          AcquisitionOutcome.cancelled,
        }.contains(outcome),
        reason: outcome.name,
      );
    }
    expect(isFinalAcquisitionOutcome(AcquisitionOutcome.pending), isFalse);
  });

  test('one row of each outcome: only the resolved ones go', () async {
    for (final outcome in AcquisitionOutcome.values) {
      await record('p', 'P', outcome.name, outcome);
    }
    final count = await store.clearResolved();
    expect(count.deleted, 3);
    expect(count.kept, AcquisitionOutcome.values.length - 3);
    expect(await remaining(), {
      AcquisitionOutcome.pending,
      AcquisitionOutcome.unknown,
      AcquisitionOutcome.unverified,
    });
  });

  test('a history with only unresolved records deletes nothing', () async {
    await record('p', 'P', 'a', AcquisitionOutcome.pending);
    await record('p', 'P', 'b', AcquisitionOutcome.unknown);
    final count = await store.clearResolved();
    expect(count.deleted, 0);
    expect(count.kept, 2);
    expect(await store.list(), hasLength(2));
  });

  test('a history with only resolved records is emptied', () async {
    await record('p', 'P', 'a', AcquisitionOutcome.completed);
    await record('p', 'P', 'b', AcquisitionOutcome.failed);
    final count = await store.clearResolved();
    expect(count.deleted, 2);
    expect(count.kept, 0);
    expect(await store.list(), isEmpty);
  });

  test('an empty store clears to zero and stays usable', () async {
    final count = await store.clearResolved();
    expect((count.deleted, count.kept), (0, 0));
    await record('p', 'P', 'a', AcquisitionOutcome.pending);
    expect(await store.list(), hasLength(1));
  });

  test(
    'a paid download still in progress stays listed after a clear',
    () async {
      await record('p', 'P', 'done', AcquisitionOutcome.completed);
      final pendingId = await record(
        'p',
        'P',
        'live',
        AcquisitionOutcome.pending,
      );
      await store.clearResolved();

      final clock = FakeClock(DateTime.utc(2026, 12, 23));
      final entitlement = FakeEntitlementPort(
        (_) async => const EntitlementVerified(),
      );
      final connectivity = FakeConnectivity();
      final pending = PendingAcquisitions(
        entitlement: entitlement,
        connectivity: connectivity,
        clock: clock,
        audit: store,
      );
      final downloads = PendingDownloads(
        audit: store,
        pending: pending,
        clock: clock,
      );
      addTearDown(downloads.dispose);
      final items = await downloads.list();
      expect(items.map((i) => i.attemptId), [pendingId]);
    },
  );

  test('a clear survives closing and reopening the database', () async {
    // The test opens the same file twice, one after the other, on purpose.
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final dir = Directory.systemTemp.createTempSync('srd-217-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/library.sqlite');
    final first = LibraryDatabase(NativeDatabase(file));
    final firstStore = DriftAcquisitionAuditStore(
      first,
      redact: _redact,
      newId: () => 'reopen-${++ids}',
    );
    final done = await firstStore.start(
      pluginId: 'mock-store',
      pluginName: 'Mock Store',
      sourceId: 'dracula',
      title: 'Dracula',
      creditCost: 1,
    );
    await firstStore.complete(done.id);
    final live = await firstStore.start(
      pluginId: 'mock-store',
      pluginName: 'Mock Store',
      sourceId: 'emma',
      title: 'Emma',
      creditCost: 1,
    );
    expect((await firstStore.clearResolved()).deleted, 1);
    await first.close();

    final second = LibraryDatabase(NativeDatabase(file));
    addTearDown(second.close);
    final rows = await DriftAcquisitionAuditStore(
      second,
      redact: _redact,
      newId: () => 'unused',
    ).list();
    expect([for (final r in rows) r.id], [live.id]);
  });
}
