// The platform channels in an engine without an activity (PLY-606): when the
// media service starts Golpo headless, a channel that is missing must give a
// defined soft outcome, never an exception. On Android the activity-free
// channels (system volume, output switcher) are registered on every engine
// and the permission channels answer `unavailable` until the activity
// attaches; a missing channel (no handler at all) is the worst case and is
// what these tests leave the channels as.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/audio/nearby_devices_permission_adapter.dart';
import 'package:golpo/platform/audio/notification_permission_adapter.dart';
import 'package:golpo/platform/audio/output_switcher.dart';
import 'package:golpo/platform/audio/system_volume_port.dart';
import 'package:golpo/platform/local_network/local_network_access.dart';
import 'package:golpo_core/golpo_core.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  void answer(String channel, Object? Function(MethodCall call)? reply) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          MethodChannel(channel),
          reply == null ? null : (call) async => reply(call),
        );
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(channel), null),
    );
  }

  group('a missing channel gives the soft outcome', () {
    test('system volume: no level, and setting it does nothing', () async {
      final port = ChannelSystemVolumePort();
      expect(await port.current(), isNull);
      await expectLater(port.setVolume(0.5), completes);
    });

    test('output switcher: the switch failed', () async {
      final switcher = AndroidOutputSwitcher(android: true);
      expect(await switcher.call('7'), OutputSwitchOutcome.failed);
    });

    test('Nearby devices: unavailable, and settings not opened', () async {
      final port = NearbyDevicesPermissionAdapter(android: true);
      expect(await port.status(), NearbyDevicesStatus.unavailable);
      expect(await port.request(), NearbyDevicesStatus.unavailable);
      expect(await port.openSettings(), isFalse);
    });

    test('notification permission: unavailable', () async {
      final port = NotificationPermissionAdapter(android: true);
      expect(await port.status(), NotificationPermissionStatus.unavailable);
      expect(await port.request(), NotificationPermissionStatus.unavailable);
    });
  });

  group('the headless answer of the permission channels', () {
    test('the home network reads `unavailable`: not known', () async {
      answer(localNetworkPermissionChannelName, (_) => 'unavailable');
      final access = ChannelLocalNetworkAccess(
        platform: TargetPlatform.android,
      );
      expect(await access.status(), LocalNetworkStatus.unknown);
      expect(await access.request(), LocalNetworkStatus.unknown);
    });

    test('Nearby devices reads `unavailable`', () async {
      answer(
        nearbyDevicesPermissionChannelName,
        (call) => call.method == 'openSettings' ? false : 'unavailable',
      );
      final port = NearbyDevicesPermissionAdapter(android: true);
      expect(await port.status(), NearbyDevicesStatus.unavailable);
      expect(await port.request(), NearbyDevicesStatus.unavailable);
      expect(await port.openSettings(), isFalse);
    });

    test('notification permission reads `unavailable`', () async {
      answer(notificationPermissionChannelName, (_) => 'unavailable');
      final port = NotificationPermissionAdapter(android: true);
      expect(await port.status(), NotificationPermissionStatus.unavailable);
      expect(await port.request(), NotificationPermissionStatus.unavailable);
    });

    test('a headless first play neither asks nor records it', () async {
      answer(notificationPermissionChannelName, (_) => 'unavailable');
      final settings = InMemoryPlaybackSettingsStore();
      final status = await NotificationPermissionPolicy(
        port: NotificationPermissionAdapter(android: true),
        settings: settings,
      ).askOnFirstPlay();
      expect(status, NotificationPermissionStatus.unavailable);
      expect(await settings.notificationPermissionAsked(), isFalse);
    });
  });
}
