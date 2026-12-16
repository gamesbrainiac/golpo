/// A scripted [NearbyDevicesPermissionPort].
library;

import '../nearby_devices_permission.dart';

/// A Nearby devices permission for tests. [request] counts the prompts and
/// answers with [answer].
final class FakeNearbyDevicesPermissionPort
    implements NearbyDevicesPermissionPort {
  /// Creates a port whose status is [current].
  FakeNearbyDevicesPermissionPort([
    this.current = NearbyDevicesStatus.notRequired,
  ]);

  /// The status now.
  NearbyDevicesStatus current;

  /// What a prompt answers with.
  NearbyDevicesStatus answer = NearbyDevicesStatus.granted;

  /// Called when a prompt is answered with granted (the platform then shows
  /// Bluetooth names and moves audio directly).
  void Function()? onGranted;

  /// How many system prompts were shown.
  int requests = 0;

  /// How many times the settings page was opened.
  int settingsOpened = 0;

  /// How many times the status was read.
  int statusReads = 0;

  @override
  Future<NearbyDevicesStatus> status() async {
    statusReads++;
    return current;
  }

  @override
  Future<NearbyDevicesStatus> request() async {
    requests++;
    current = answer;
    if (current == NearbyDevicesStatus.granted) onGranted?.call();
    return current;
  }

  @override
  Future<bool> openSettings() async {
    settingsOpened++;
    return true;
  }
}
