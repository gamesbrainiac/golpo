@Timeout(Duration(seconds: 30))
library;

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/download_manager_rig.dart';

DownloadEntry _entry({String plugin = 'p', bool once = false}) => DownloadEntry(
  id: 'e',
  kind: DownloadKind.audiobook,
  bookId: 'b',
  pluginId: plugin,
  itemId: 'i',
  title: 't',
  state: DownloadEntryState.queued,
  queueOrder: 1,
  cellularOnce: once,
  enqueuedAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

void main() {
  group('NetworkPolicy', () {
    const policy = NetworkPolicy();
    final settings = DownloadNetworkSettings.defaults();

    test('unmetered networks pass, metered ones wait for Wi-Fi', () {
      for (final k in [NetworkKind.wifi, NetworkKind.ethernet]) {
        expect(policy.decide(_entry(), k, settings).allowed, isTrue);
      }
      for (final k in [NetworkKind.cellular, NetworkKind.metered]) {
        expect(policy.decide(_entry(), k, settings).reason, WaitingReason.wifi);
      }
    });

    test('offline waits for network even with the one-off override', () {
      expect(
        policy
            .decide(
              _entry(),
              NetworkKind.offline,
              settings,
              oneOffCellular: true,
            )
            .reason,
        WaitingReason.network,
      );
    });

    test('the one-off override passes cellular', () {
      expect(
        policy
            .decide(
              _entry(),
              NetworkKind.cellular,
              settings,
              oneOffCellular: true,
            )
            .allowed,
        isTrue,
      );
    });
  });

  group('DownloadNetworkSettings', () {
    test('defaults: Wi-Fi only on, plugins inherit', () async {
      final db = LibraryDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final s = await DownloadNetworkSettings.load(DriftSettingsStore(db));
      expect(s.wifiOnly, isTrue);
      expect(s.modeOf('p'), NetworkMode.inherit);
      expect(s.wifiOnlyFor('p'), isTrue);
    });

    test('values persist and the per-plugin mode wins', () async {
      final db = LibraryDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final store = DriftSettingsStore(db);
      final s = await DownloadNetworkSettings.load(store);
      var changes = 0;
      s.changes.listen((_) => changes++);
      await s.setWifiOnly(false);
      await s.setMode('a', NetworkMode.wifiOnly);
      await s.setMode('b', NetworkMode.anyNetwork);
      expect(changes, 3);
      final again = await DownloadNetworkSettings.load(store);
      expect(again.wifiOnly, isFalse);
      expect(again.wifiOnlyFor('a'), isTrue);
      expect(again.wifiOnlyFor('b'), isFalse);
      expect(again.wifiOnlyFor('c'), isFalse);
      await again.setMode('a', NetworkMode.inherit);
      await again.setWifiOnly(true);
      expect(
        (await store.readAll()).keys.where((k) => k.startsWith('downloads.')),
        ['downloads.network.b'],
      );
    });
  });

  group('StoragePolicy', () {
    const policy = StoragePolicy();

    test('needs the remaining bytes plus 10 percent', () {
      expect(StoragePolicy.requiredFor(1000), 1100);
      expect(policy.check(1000, 1100).allowed, isTrue);
      final low = policy.check(1000, 1099);
      expect(low.reason, WaitingReason.storage);
      expect(low.neededBytes, 1100);
      expect(low.freeBytes, 1099);
    });
  });

  group('manager scheduling', () {
    late DownloadManagerRig rig;

    tearDown(() => rig.close());

    test(
      'waiting entries keep order, take no slot, and start on Wi-Fi',
      () async {
        rig = DownloadManagerRig();
        rig.connectivity.kind = NetworkKind.cellular;
        await rig.enqueue('A');
        await rig.enqueue('B');
        await rig.enqueue('C');
        expect(await rig.titlesIn(DownloadEntryState.waiting), ['A', 'B', 'C']);
        expect(rig.engine.started, isEmpty);
        rig.connectivity.kind = NetworkKind.wifi;
        await rig.settle();
        expect(rig.startOrder, ['A', 'B']);
        expect(await rig.titlesIn(DownloadEntryState.queued), ['C']);
      },
    );

    test('a waiting entry does not block a later one that may go', () async {
      rig = DownloadManagerRig();
      rig.connectivity.kind = NetworkKind.cellular;
      await rig.networkSettings.setMode('any', NetworkMode.anyNetwork);
      await rig.enqueue('A');
      await rig.enqueue('B', pluginId: 'any');
      expect(await rig.titlesIn(DownloadEntryState.waiting), ['A']);
      expect(rig.startOrder, ['B']);
    });

    test(
      'losing Wi-Fi stops the transfer and keeps the partial file',
      () async {
        rig = DownloadManagerRig();
        await rig.enqueue('A');
        rig.engine.progress(rig.transferOf('A', 0), 400);
        rig.connectivity.kind = NetworkKind.offline;
        await rig.settle();
        final entry = (await rig.store.queue()).single;
        expect(entry.state, DownloadEntryState.waiting);
        expect(entry.stateReason, 'waiting-network');
        expect(rig.engine.paused, [rig.transferOf('A', 0)]);
        expect(rig.engine.cancelled, isEmpty);
        expect((await rig.store.files(entry.id)).single.bytesDone, 400);
        rig.connectivity.kind = NetworkKind.wifi;
        await rig.settle();
        expect(rig.engine.started.last.offset, 400);
      },
    );

    test('settings changes re-schedule both ways', () async {
      rig = DownloadManagerRig();
      rig.connectivity.kind = NetworkKind.cellular;
      await rig.enqueue('A');
      await rig.networkSettings.setWifiOnly(false);
      await rig.settle();
      expect(rig.transferringTitles, ['A']);
      await rig.networkSettings.setWifiOnly(true);
      await rig.settle();
      expect(rig.transferringTitles, isEmpty);
      expect(await rig.titlesIn(DownloadEntryState.waiting), ['A']);
    });

    test(
      'the one-off override is per entry, saved nowhere, and ends',
      () async {
        rig = DownloadManagerRig();
        rig.connectivity.kind = NetworkKind.cellular;
        await rig.enqueue('A');
        await rig.enqueue('B');
        expect(
          await rig.manager.downloadNowOnCellular(rig.idOf('A')),
          isA<ControlDone>(),
        );
        await rig.settle();
        expect(rig.startOrder, ['A']);
        expect(await rig.titlesIn(DownloadEntryState.waiting), ['B']);
        expect(rig.networkSettings.wifiOnly, isTrue);
        // It ends when the entry does: here by Wi-Fi loss and return, the
        // override still applies; after completion the flag is cleared.
        await rig.finishTitle('A');
        final a = (await rig.store.queue(states: {DownloadEntryState.finished}))
            .single;
        expect(a.cellularOnce, isFalse);
        // Not offered to an entry that is not waiting for Wi-Fi.
        expect(
          await rig.manager.downloadNowOnCellular(rig.idOf('A')),
          isA<ControlRefused>(),
        );
      },
    );

    test('offline entry cannot be overridden', () async {
      rig = DownloadManagerRig();
      rig.connectivity.kind = NetworkKind.offline;
      await rig.enqueue('A');
      expect(
        await rig.manager.downloadNowOnCellular(rig.idOf('A')),
        isA<ControlRefused>(),
      );
      expect(rig.descriptorLookups, 0);
    });

    test('low storage holds, and freed space releases', () async {
      rig = DownloadManagerRig(freeBytes: 1000);
      await rig.enqueue('A'); // 1000 bytes needs 1100
      final entry = (await rig.store.queue()).single;
      expect(entry.state, DownloadEntryState.waiting);
      expect(entry.stateReason, 'low-storage');
      expect(rig.engine.started, isEmpty);
      rig.freeSpace!.free = 1100;
      await rig.settle();
      expect(rig.transferringTitles, ['A']);
    });
  });
}
