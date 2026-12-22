// The platform connectivity (task 3.38 of add-search-and-downloads): the
// mapping from the package's transports to the core's network kinds, the
// debounce, the replay, errors and disposal, over a fake source.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/connectivity/platform_connectivity.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';

import '../../support/fake_connectivity_source.dart';

void main() {
  late FakeConnectivitySource source;
  late FakeClock clock;
  late PlatformConnectivity connectivity;

  Future<void> begin([List<ConnectivityResult>? first]) async {
    source = FakeConnectivitySource(first ?? const [ConnectivityResult.wifi]);
    clock = FakeClock();
    connectivity = PlatformConnectivity(source: source, clock: clock);
    addTearDown(connectivity.dispose);
    await connectivity.start();
  }

  group('mapping', () {
    final cases = <String, (List<ConnectivityResult>, NetworkKind)>{
      'Wi-Fi': ([ConnectivityResult.wifi], NetworkKind.wifi),
      'Ethernet': ([ConnectivityResult.ethernet], NetworkKind.ethernet),
      'mobile data': ([ConnectivityResult.mobile], NetworkKind.cellular),
      'none': ([ConnectivityResult.none], NetworkKind.offline),
      'VPN alone': ([ConnectivityResult.vpn], NetworkKind.metered),
      'Bluetooth': ([ConnectivityResult.bluetooth], NetworkKind.metered),
      'other': ([ConnectivityResult.other], NetworkKind.metered),
      'an empty list': (<ConnectivityResult>[], NetworkKind.metered),
      'mobile with Wi-Fi': (
        [ConnectivityResult.mobile, ConnectivityResult.wifi],
        NetworkKind.wifi,
      ),
      'mobile with Ethernet': (
        [ConnectivityResult.mobile, ConnectivityResult.ethernet],
        NetworkKind.ethernet,
      ),
      'Wi-Fi over a VPN': (
        [ConnectivityResult.vpn, ConnectivityResult.wifi],
        NetworkKind.wifi,
      ),
      'mobile over a VPN': (
        [ConnectivityResult.vpn, ConnectivityResult.mobile],
        NetworkKind.cellular,
      ),
    };
    for (final MapEntry(key: name, value: (results, kind)) in cases.entries) {
      test('$name is $kind', () async {
        await begin(results);
        expect(connectivity.kind, kind);
        expect(connectivity.isOnline, kind != NetworkKind.offline);
      });
    }

    test('unknown is online and counts as metered', () async {
      await begin([ConnectivityResult.vpn]);
      expect(connectivity.isOnline, isTrue);
      expect(connectivity.kind.isMetered, isTrue);
    });
  });

  test('before the first read it says online with an unknown network', () {
    connectivity = PlatformConnectivity(
      source: FakeConnectivitySource(),
      clock: FakeClock(),
    );
    expect(connectivity.isOnline, isTrue);
    expect(connectivity.kind, NetworkKind.metered);
  });

  test('a change is published after the debounce, not before', () async {
    await begin();
    final kinds = <NetworkKind>[];
    connectivity.kindChanges.listen(kinds.add);
    await pumpEventQueue();
    expect(kinds, [NetworkKind.wifi], reason: 'the replayed latest value');

    source.set([ConnectivityResult.mobile]);
    clock.advance(connectivityDebounce - const Duration(milliseconds: 1));
    expect(connectivity.kind, NetworkKind.wifi);
    clock.advance(const Duration(milliseconds: 1));
    expect(connectivity.kind, NetworkKind.cellular);
    await pumpEventQueue();
    expect(kinds, [NetworkKind.wifi, NetworkKind.cellular]);
  });

  test('a Wi-Fi handover (Wi-Fi, none, Wi-Fi) publishes nothing', () async {
    await begin();
    final kinds = <NetworkKind>[];
    connectivity.kindChanges.listen(kinds.add);
    await pumpEventQueue();
    source.set([ConnectivityResult.none]);
    clock.advance(const Duration(milliseconds: 300));
    source.set([ConnectivityResult.wifi]);
    clock.advance(connectivityDebounce * 2);
    await pumpEventQueue();
    expect(kinds, [NetworkKind.wifi]);
    expect(connectivity.kind, NetworkKind.wifi);
    expect(clock.pendingTimers, 0);
  });

  test('only distinct changes are emitted on both streams', () async {
    await begin();
    final online = <bool>[];
    final kinds = <NetworkKind>[];
    connectivity.changes.listen(online.add);
    connectivity.kindChanges.listen(kinds.add);
    await pumpEventQueue();

    source.set([ConnectivityResult.wifi, ConnectivityResult.vpn]);
    clock.advance(connectivityDebounce);
    source.set([ConnectivityResult.mobile]);
    clock.advance(connectivityDebounce);
    source.set([ConnectivityResult.none]);
    clock.advance(connectivityDebounce);
    source.set([ConnectivityResult.none]);
    clock.advance(connectivityDebounce);
    source.set([ConnectivityResult.wifi]);
    clock.advance(connectivityDebounce);
    await pumpEventQueue();

    expect(kinds, [
      NetworkKind.wifi,
      NetworkKind.cellular,
      NetworkKind.offline,
      NetworkKind.wifi,
    ]);
    expect(online, [true, false, true], reason: 'mobile to Wi-Fi is no change');
  });

  test('a late subscriber gets the latest value', () async {
    await begin([ConnectivityResult.mobile]);
    expect(await connectivity.kindChanges.first, NetworkKind.cellular);
    expect(await connectivity.changes.first, isTrue);
    source.set([ConnectivityResult.none]);
    clock.advance(connectivityDebounce);
    expect(await connectivity.kindChanges.first, NetworkKind.offline);
    expect(await connectivity.changes.first, isFalse);
  });

  test('the first value is read at start and published at once', () async {
    source = FakeConnectivitySource([ConnectivityResult.none]);
    clock = FakeClock();
    connectivity = PlatformConnectivity(source: source, clock: clock);
    addTearDown(connectivity.dispose);
    await connectivity.start();
    expect(connectivity.isOnline, isFalse);
    expect(clock.pendingTimers, 0);
  });

  group('errors', () {
    test(
      'a failing first read is online and unknown, and never throws',
      () async {
        source = FakeConnectivitySource()..failCurrentWith = StateError('boom');
        clock = FakeClock();
        connectivity = PlatformConnectivity(source: source, clock: clock);
        addTearDown(connectivity.dispose);
        await connectivity.start();
        expect(connectivity.isOnline, isTrue);
        expect(connectivity.kind, NetworkKind.metered);
      },
    );

    test('an error on the change stream becomes unknown and online', () async {
      await begin();
      source.emitError(StateError('boom'));
      clock.advance(connectivityDebounce);
      expect(connectivity.isOnline, isTrue);
      expect(connectivity.kind, NetworkKind.metered);
      source.set([ConnectivityResult.mobile]);
      clock.advance(connectivityDebounce);
      expect(
        connectivity.kind,
        NetworkKind.cellular,
        reason: 'still listening',
      );
    });
  });

  group('dispose', () {
    test(
      'stops listening, drops a pending change and ends the streams',
      () async {
        await begin();
        final done = Completer<void>();
        connectivity.kindChanges.listen((_) {}, onDone: done.complete);
        source.set([ConnectivityResult.mobile]);
        await connectivity.dispose();
        expect(source.hasListener, isFalse);
        expect(clock.pendingTimers, 0);
        await done.future;
        expect(connectivity.kind, NetworkKind.wifi);
        expect(await connectivity.kindChanges.toList(), isEmpty);
        await connectivity.dispose();
      },
    );
  });
}
