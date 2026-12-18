@Tags(['audio-output'])
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

const _kitchen = RemoteDevice(id: 'k', name: 'Kitchen');
const _den = RemoteDevice(id: 'd', name: 'Den');

void main() {
  group('CastDiscoveryController', () {
    late SimulatedCastNetwork network;
    late FakeCastClient client;
    late FakeNearbyDevicesPermissionPort permission;
    late CastDiscoveryController controller;

    setUp(() {
      network = SimulatedCastNetwork()..bringOnline(_kitchen);
      client = FakeCastClient(network: network);
      permission = FakeNearbyDevicesPermissionPort(NearbyDevicesStatus.granted);
      controller = CastDiscoveryController(
        client: client,
        permission: permission,
      );
    });

    test('starts nothing before the picker opens', () {
      expect(client.discoveryStarts, 0);
      expect(client.devices, isEmpty);
    });

    test('open starts discovery and lists receivers, close stops', () async {
      expect(await controller.open(), CastDiscoveryOutcome.scanning);
      expect(client.devices, [_kitchen]);
      network.bringOnline(_den);
      expect(client.devices, [_kitchen, _den]);
      await controller.close();
      expect(client.discoveryState, CastDiscoveryState.idle);
      expect(client.devices, isEmpty);
      expect(client.discoveryStops, 1);
    });

    test('no scan while the permission is not explained or denied', () async {
      for (final status in [
        NearbyDevicesStatus.denied,
        NearbyDevicesStatus.deniedForGood,
        NearbyDevicesStatus.unavailable,
      ]) {
        permission.current = status;
        expect(await controller.open(), CastDiscoveryOutcome.permissionNeeded);
        expect(client.discoveryStarts, 0);
      }
    });

    test('open again after the permission is granted starts it', () async {
      permission.current = NearbyDevicesStatus.denied;
      await controller.open();
      permission.current = NearbyDevicesStatus.granted;
      expect(await controller.open(), CastDiscoveryOutcome.scanning);
      expect(client.discoveryStarts, 1);
    });

    test('a platform needing no permission scans', () async {
      permission.current = NearbyDevicesStatus.notRequired;
      expect(await controller.open(), CastDiscoveryOutcome.scanning);
    });

    test('missing Google Play services report unavailable', () async {
      client.simulateUnavailable();
      expect(await controller.open(), CastDiscoveryOutcome.unavailable);
      expect(client.devices, isEmpty);
    });

    test('close without open does nothing', () async {
      await controller.close();
      expect(client.discoveryStops, 0);
    });
  });

  group('labelCastDevices', () {
    test('drops repeated ids and numbers repeated names', () {
      final labelled = labelCastDevices(const [
        _kitchen,
        RemoteDevice(id: 'k', name: 'Kitchen'),
        RemoteDevice(id: 'k2', name: 'Kitchen'),
        RemoteDevice(id: 'x', name: ' '),
      ]);
      expect(labelled.map((d) => d.name), [
        'Kitchen',
        'Kitchen (2)',
        'Cast speaker',
      ]);
      expect(labelled.map((d) => d.id), ['k', 'k2', 'x']);
    });
  });

  group('picker model', () {
    test(
      'lists discovered receivers as Cast rows, the last used first',
      () async {
        final network = SimulatedCastNetwork()
          ..bringOnline(_den)
          ..bringOnline(_kitchen);
        final client = FakeCastClient(network: network);
        final memory = LastOutputMemory()
          ..remember(
            const OutputChoice(
              id: 'remote:k',
              route: OutputRoute(kind: OutputKind.cast, name: 'Kitchen'),
              isCurrent: true,
            ),
          );
        final coordinator = DefaultOutputCoordinator(
          platform: OutputPlatform.android,
          local: FakeLocalOutputPort(const [
            LocalOutput(
              id: 'phone',
              route: OutputRoute.phoneSpeaker,
              isCurrent: true,
            ),
          ]),
          remote: client,
          memory: memory,
        );
        await coordinator.start();
        expect(coordinator.choices.where((c) => c.isRemote), isEmpty);
        await client.startDiscovery();
        await Future<void>.delayed(Duration.zero);
        final casts = coordinator.choices.where(
          (c) => c.kind == OutputKind.cast,
        );
        expect(casts.map((c) => c.route.name), ['Kitchen', 'Den']);
        await coordinator.dispose();
      },
    );
  });
}
