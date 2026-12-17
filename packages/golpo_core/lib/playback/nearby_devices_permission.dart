/// The Android "Nearby devices" permission as the "Play on" picker sees it
/// (add-playback task 7.21, spec "Permissions on first use").
library;

import 'dart:async';

/// Where the Nearby devices permission stands.
enum NearbyDevicesStatus {
  /// Allowed: Bluetooth outputs are listed by name and a row moves the sound
  /// directly.
  granted,

  /// Not allowed yet (never asked, or refused once). The system prompt can
  /// still be shown.
  denied,

  /// Refused so that the system prompt no longer appears: only the system
  /// settings can allow it.
  deniedForGood,

  /// The platform has no such permission (Android before 12, iOS, hosts).
  notRequired,

  /// The platform cannot answer now: no activity to ask through (Golpo was
  /// started by the media service, or its activity is gone; PLY-606). The
  /// picker shows no prompt; it reads the status again when it opens.
  unavailable,
}

/// The platform's Nearby devices permission.
abstract interface class NearbyDevicesPermissionPort {
  /// The current status; never prompts.
  Future<NearbyDevicesStatus> status();

  /// Shows the system prompt and completes with the status after it. May
  /// take as long as the user does.
  Future<NearbyDevicesStatus> request();

  /// Opens this app's page in the system settings; false when it could not.
  Future<bool> openSettings();
}

/// A port for platforms without the permission: always
/// [NearbyDevicesStatus.notRequired].
final class NoNearbyDevicesPermission implements NearbyDevicesPermissionPort {
  /// Creates the port.
  const NoNearbyDevicesPermission();

  @override
  Future<NearbyDevicesStatus> status() async => NearbyDevicesStatus.notRequired;

  @override
  Future<NearbyDevicesStatus> request() async =>
      NearbyDevicesStatus.notRequired;

  @override
  Future<bool> openSettings() async => false;
}
