@Tags(['audio-output'])
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/cast/channel_local_network_monitor.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel(ChannelLocalNetworkMonitor.channelName);
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<void> push(Object? address) => messenger.handlePlatformMessage(
    channel.name,
    channel.codec.encodeMethodCall(MethodCall('address', address)),
    (_) {},
  );

  test('asks nothing before it is started, then follows the address', () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return '192.168.1.20';
    });
    final monitor = ChannelLocalNetworkMonitor(channel);
    addTearDown(monitor.dispose);
    final seen = <String?>[];
    monitor.wifiAddressChanges.listen(seen.add);
    expect(monitor.wifiAddress, isNull);
    expect(calls, isEmpty);
    await monitor.start();
    await monitor.start();
    expect(calls, ['watch']);
    expect(monitor.wifiAddress, '192.168.1.20');
    await push('192.168.1.20');
    await push(null);
    await push('192.168.1.21');
    expect(seen, ['192.168.1.20', null, '192.168.1.21']);
  });

  test('without the channel the phone is not on Wi-Fi', () async {
    final monitor = ChannelLocalNetworkMonitor(channel);
    addTearDown(monitor.dispose);
    await monitor.start();
    expect(monitor.wifiAddress, isNull);
  });
}
