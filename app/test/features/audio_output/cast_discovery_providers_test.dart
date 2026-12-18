@Tags(['audio-output'])
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/play_on_providers.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';

void main() {
  test('Cast discovery runs only while the picker model lives and only '
      'after the permission is allowed', () async {
    final network = SimulatedCastNetwork()
      ..bringOnline(const RemoteDevice(id: 'k', name: 'Kitchen'));
    final client = FakeCastClient(network: network);
    final permission = FakeNearbyDevicesPermissionPort(
      NearbyDevicesStatus.denied,
    );
    final container = ProviderContainer(
      overrides: [
        castClientProvider.overrideWithValue(client),
        nearbyDevicesPermissionPortProvider.overrideWithValue(permission),
      ],
    );
    addTearDown(container.dispose);

    final subscription = container.listen(outputCoordinatorProvider, (_, _) {});
    await container.read(outputCoordinatorProvider.future);
    expect(client.discoveryStarts, 0, reason: 'not explained or allowed yet');

    permission.current = NearbyDevicesStatus.granted;
    container.invalidate(outputCoordinatorProvider);
    final coordinator = await container.read(outputCoordinatorProvider.future);
    expect(client.discoveryStarts, 1);
    expect(
      coordinator.choices.where((c) => c.kind == OutputKind.cast).length,
      1,
    );

    subscription.close();
    await Future<void>.delayed(Duration.zero);
    expect(client.discoveryState, CastDiscoveryState.idle);
  });
}
