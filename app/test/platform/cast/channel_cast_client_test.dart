import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/cast/cast_receiver_config.dart';
import 'package:golpo/platform/cast/channel_cast_client.dart';
import 'package:golpo_core/golpo_core.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel(ChannelCastClient.channelName);

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<void> pushDevices(List<Map<String, String>> devices) =>
      messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall('devices', devices)),
        (_) {},
      );

  test(
    'start sends the receiver app id and lists what native reports',
    () async {
      final calls = <String>[];
      Object? startArguments;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'startDiscovery') {
          startArguments = call.arguments;
          return 'scanning';
        }
        return null;
      });
      final client = ChannelCastClient(channel);
      await client.startDiscovery();
      expect(client.discoveryState, CastDiscoveryState.scanning);
      expect(startArguments, {'appId': CastReceiverConfig.appId});
      final seen = <List<RemoteDevice>>[];
      client.devicesChanges.listen(seen.add);
      await pushDevices([
        {'id': 'k', 'name': 'Kitchen'},
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(client.devices, const [RemoteDevice(id: 'k', name: 'Kitchen')]);
      await client.stopDiscovery();
      expect(calls, ['startDiscovery', 'stopDiscovery']);
      expect(client.devices, isEmpty);
      await pushDevices([
        {'id': 'late', 'name': 'Late'},
      ]);
      expect(client.devices, isEmpty);
      expect(client.discoveryState, CastDiscoveryState.idle);
    },
  );

  test('unavailable answer and a missing channel report unavailable', () async {
    messenger.setMockMethodCallHandler(channel, (call) async => 'unavailable');
    final unavailable = ChannelCastClient(channel);
    await unavailable.startDiscovery();
    expect(unavailable.discoveryState, CastDiscoveryState.unavailable);

    messenger.setMockMethodCallHandler(channel, null);
    final missing = ChannelCastClient(channel);
    await missing.startDiscovery();
    expect(missing.discoveryState, CastDiscoveryState.unavailable);
    expect(missing.devices, isEmpty);
  });

  test('session calls without a platform answer throw UnsupportedError', () {
    messenger.setMockMethodCallHandler(channel, null);
    expect(ChannelCastClient(channel).play, throwsUnsupportedError);
  });
}
