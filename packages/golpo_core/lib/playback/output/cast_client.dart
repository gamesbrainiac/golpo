/// The Cast client the platform channel implements and the discovery rules
/// around it (add-playback task 7.8; design decision 14).
library;

import 'dart:async';

import '../nearby_devices_permission.dart';
import 'remote_transport.dart';

/// Whether the platform is looking for Cast receivers.
enum CastDiscoveryState {
  /// Not looking (never started, or stopped).
  idle,

  /// Looking: the device list follows what the network shows.
  scanning,

  /// The platform cannot discover Cast receivers (no Google Play services,
  /// no Cast framework, a host without a channel). The picker lists no Cast
  /// rows and nothing fails.
  unavailable,
}

/// The Cast SDK behind a platform channel (`app/lib/platform/cast/`): the
/// design's discover, connect, load, play, pause, seek, set rate, set volume,
/// status stream and disconnect. Task 7.8 implements discovery
/// ([startDiscovery], [stopDiscovery], [devices]); the session calls are
/// declared by [RemoteTransport] and used by `RemotePlaybackSession` (task
/// 7.9).
///
/// [devices] lists the receivers found while discovery runs and is empty
/// while it does not.
abstract interface class CastClient implements RemoteTransport {
  /// What discovery does now.
  CastDiscoveryState get discoveryState;

  /// [discoveryState] after each change. A broadcast stream.
  Stream<CastDiscoveryState> get discoveryStateChanges;

  /// Starts looking for receivers. Never throws: a platform that cannot ends
  /// in [CastDiscoveryState.unavailable]. Calling it while scanning does
  /// nothing.
  Future<void> startDiscovery();

  /// Stops looking and empties [devices] (a receiver with a running session
  /// stays). Never throws.
  Future<void> stopDiscovery();

  /// The IP address of the receiver [id] on the local network as text, or
  /// null when it is not known. The local file server answers this address
  /// and no other. Never throws. Do not log it.
  Future<String?> receiverAddress(String id);

  /// Stops a receiver that still plays for a session of an earlier run of the
  /// app (the process was killed while it cast). It never starts a session
  /// and touches nothing when there was none. Never throws. See
  /// `LeftoverSessionGuard`.
  Future<CastLeftover> endLeftover();
}

/// What became of a session that outlived the app ([CastClient.endLeftover]).
enum CastLeftover {
  /// There was none.
  none,

  /// The receiver confirmed that it stopped, or that nothing of Golpo runs
  /// there any more.
  ended,

  /// The receiver could not be reached in time: it may still sound.
  unconfirmed,
}

/// How [CastDiscoveryController.open] ended.
enum CastDiscoveryOutcome {
  /// Discovery runs.
  scanning,

  /// The Nearby devices permission is missing or not explained yet, so
  /// nothing was started (spec "Permissions on first use").
  permissionNeeded,

  /// The platform cannot discover Cast receivers.
  unavailable,
}

/// Runs Cast discovery only while the "Play on" picker is open and only when
/// the Nearby devices permission has been answered with yes (or the platform
/// needs none): no scanning before the explanation, none in the background.
final class CastDiscoveryController {
  /// Creates a controller over [client] and [permission].
  CastDiscoveryController({required this.client, required this.permission});

  /// The Cast client whose discovery this runs.
  final CastClient client;

  /// The Nearby devices permission that gates it.
  final NearbyDevicesPermissionPort permission;
  var _open = false;

  /// Whether the picker is open and discovery was asked for.
  bool get isOpen => _open;

  /// The picker opened (or the permission changed while it is open): starts
  /// discovery when the permission allows it. Safe to call again.
  Future<CastDiscoveryOutcome> open() async {
    _open = true;
    final NearbyDevicesStatus status;
    try {
      status = await permission.status();
    } on Object {
      return CastDiscoveryOutcome.permissionNeeded;
    }
    if (!_open) return CastDiscoveryOutcome.permissionNeeded;
    switch (status) {
      case NearbyDevicesStatus.granted:
      case NearbyDevicesStatus.notRequired:
        await client.startDiscovery();
        if (!_open) {
          // Closed while starting: do not leave a scan behind.
          await client.stopDiscovery();
          return CastDiscoveryOutcome.permissionNeeded;
        }
        return client.discoveryState == CastDiscoveryState.unavailable
            ? CastDiscoveryOutcome.unavailable
            : CastDiscoveryOutcome.scanning;
      case NearbyDevicesStatus.denied:
      case NearbyDevicesStatus.deniedForGood:
      case NearbyDevicesStatus.unavailable:
        return CastDiscoveryOutcome.permissionNeeded;
    }
  }

  /// The picker closed: stops discovery.
  Future<void> close() async {
    if (!_open) return;
    _open = false;
    await client.stopDiscovery();
  }
}

/// The receivers the picker lists from the raw [found] ones: one per id (the
/// first wins), a nameless receiver called "Cast speaker", and receivers that
/// share a name told apart as "Kitchen (2)", "Kitchen (3)" in the order found.
/// Receivers keep the order given.
List<RemoteDevice> labelCastDevices(Iterable<RemoteDevice> found) {
  final seenIds = <String>{};
  final uses = <String, int>{};
  final result = <RemoteDevice>[];
  for (final device in found) {
    if (!seenIds.add(device.id)) continue;
    final trimmed = device.name.trim();
    final base = trimmed.isEmpty ? 'Cast speaker' : trimmed;
    final count = (uses[base] ?? 0) + 1;
    uses[base] = count;
    result.add(
      RemoteDevice(id: device.id, name: count == 1 ? base : '$base ($count)'),
    );
  }
  return result;
}
