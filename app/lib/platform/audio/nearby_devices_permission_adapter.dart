import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:golpo_core/golpo_core.dart';

/// The method channel `NearbyDevicesChannel.kt` answers on (Android only).
const nearbyDevicesPermissionChannelName =
    'me.nafiulis.golpo/nearby_devices_permission';

/// golpo_core's [NearbyDevicesPermissionPort] over a small method channel to
/// the activity (no plugin: the activity's own `checkSelfPermission` and
/// `requestPermissions` of `BLUETOOTH_CONNECT` and `BLUETOOTH_SCAN`).
///
/// The channel answers `granted`, `denied`, `deniedForGood` or `notRequired`
/// (Android before 12), or `unavailable` from an engine without an activity
/// (the media service started Golpo, or the activity is gone; PLY-606); a
/// missing channel reads as unavailable too, never thrown. Without Android
/// (iOS, hosts) the adapter answers [NearbyDevicesStatus.notRequired] and
/// never touches the channel. Nothing here runs before the "Play on" picker
/// asks for it.
final class NearbyDevicesPermissionAdapter
    implements NearbyDevicesPermissionPort {
  /// Creates the adapter. [android] defaults to the running platform;
  /// [channel] is a seam for tests.
  NearbyDevicesPermissionAdapter({bool? android, MethodChannel? channel})
    : _android =
          android ??
          (!kIsWeb && defaultTargetPlatform == TargetPlatform.android),
      _channel =
          channel ?? const MethodChannel(nearbyDevicesPermissionChannelName);

  final bool _android;
  final MethodChannel _channel;

  @override
  Future<NearbyDevicesStatus> status() => _call('status');

  @override
  Future<NearbyDevicesStatus> request() => _call('request');

  @override
  Future<bool> openSettings() async {
    if (!_android) return false;
    try {
      return await _channel.invokeMethod<bool>('openSettings') ?? false;
    } on MissingPluginException {
      debugPrint('Settings not opened: no activity');
      return false;
    } on Object catch (error) {
      debugPrint('Settings not opened: $error');
      return false;
    }
  }

  Future<NearbyDevicesStatus> _call(String method) async {
    if (!_android) return NearbyDevicesStatus.notRequired;
    try {
      return switch (await _channel.invokeMethod<String>(method)) {
        'granted' => NearbyDevicesStatus.granted,
        'notRequired' => NearbyDevicesStatus.notRequired,
        'deniedForGood' => NearbyDevicesStatus.deniedForGood,
        'unavailable' => NearbyDevicesStatus.unavailable,
        _ => NearbyDevicesStatus.denied,
      };
    } on MissingPluginException {
      debugPrint('Nearby devices permission $method: no activity to ask');
      return NearbyDevicesStatus.unavailable;
    } on Object catch (error) {
      debugPrint('Nearby devices permission $method failed: $error');
      return NearbyDevicesStatus.denied;
    }
  }
}
