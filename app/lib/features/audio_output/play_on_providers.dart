import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/audio_output/cast_session_providers.dart';
import 'package:golpo/features/audio_output/output_route_providers.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/platform/audio/audio_service_setup.dart';
import 'package:golpo/platform/audio/nearby_devices_permission_adapter.dart';
import 'package:golpo/platform/audio/route_picker_view.dart';
import 'package:golpo/platform/audio/system_volume_port.dart';
import 'package:golpo/platform/cast/channel_cast_client.dart';
import 'package:golpo/platform/cast/channel_local_network_monitor.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart' show WidgetBuilder;

// What the "Play on" picker (add-playback task 7.4) reads: the outputs from
// the coordinator, the system volume and the iOS system route picker. Nothing
// here runs until the picker opens.

/// The platform whose rules the rows follow: iOS lists the current route and
/// "This phone" (never Cast); everything else lists every local output.
final outputPlatformProvider = Provider<OutputPlatform>(
  (ref) => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS
      ? OutputPlatform.ios
      : OutputPlatform.android,
);

/// The Cast client: the Google Cast framework behind a platform channel on
/// Android (task 7.8), null elsewhere: there is no Cast on iOS. Tests override
/// it with a `FakeCastClient`.
final castClientProvider = Provider<CastClient?>((ref) {
  if (kIsWeb || !Platform.isAndroid) return null;
  final client = ChannelCastClient();
  ref.onDispose(() => unawaited(client.dispose()));
  return client;
});

/// The Cast transport the picker lists receivers from: the Cast client, or
/// null where there is none; tests override it with a fake transport.
final remoteTransportProvider = Provider<RemoteTransport?>(
  (ref) => ref.watch(castClientProvider),
);

/// The system media volume: the platform channel on Android and iOS (only
/// Android answers it yet), none elsewhere. Tests override it with a fake.
final systemVolumePortProvider = Provider<SystemVolumePort?>(
  (ref) => mediaSessionSupported ? ChannelSystemVolumePort() : null,
);

/// Opens the iOS system route picker and answers whether it did. The touch
/// itself goes to the `AVRoutePickerView` laid over the button (task 7.6);
/// this is the path of VoiceOver and Switch Control, which activate the
/// Flutter button: it asks the native view to open the picker. False where
/// there is no native view, and the picker then says where to look.
final systemRoutePickerOpenerProvider = Provider<Future<bool> Function()>(
  (ref) => openNativeRoutePicker,
);

/// Builds the invisible native `AVRoutePickerView` over the iOS button: the
/// platform view on iOS, nothing elsewhere. Tests override it.
final routePickerViewBuilderProvider = Provider<WidgetBuilder>(
  (ref) => nativeRoutePickerView,
);

/// The picker's model, started: the local outputs (the phone alone where the
/// platform has no port) and the Cast devices of [remoteTransportProvider].
final outputCoordinatorProvider = FutureProvider.autoDispose<OutputCoordinator>(
  (ref) async {
    final coordinator = DefaultOutputCoordinator(
      platform: ref.watch(outputPlatformProvider),
      local: ref.watch(localOutputPortProvider) ?? _PhoneOnlyPort(),
      remote: ref.watch(remoteTransportProvider),
      session: ref.watch(remotePlaybackSessionProvider),
    );
    ref.onDispose(() => unawaited(coordinator.dispose()));
    await coordinator.start();
    // Cast discovery lives exactly as long as the picker's model: it starts
    // only when the Nearby devices permission has been answered with yes
    // (after the explanation) and stops when the picker closes.
    // Where the platform offers no Cast (iOS) the client is never touched, even
    // if one is provided: no search, no row, no local network access.
    final cast = ref.watch(outputPlatformProvider).offersCast
        ? ref.watch(castClientProvider)
        : null;
    if (cast != null) {
      // The file server needs the phone's address before a speaker is chosen.
      final network = ref.watch(localNetworkMonitorProvider);
      if (network is ChannelLocalNetworkMonitor) await network.start();
      final discovery = CastDiscoveryController(
        client: cast,
        permission: ref.watch(nearbyDevicesPermissionPortProvider),
      );
      ref.onDispose(() => unawaited(discovery.close()));
      await discovery.open();
    }
    return coordinator;
  },
);

/// The picker's rows now and after each change.
final outputChoicesProvider = StreamProvider.autoDispose<List<OutputChoice>>((
  ref,
) async* {
  final coordinator = await ref.watch(outputCoordinatorProvider.future);
  yield coordinator.choices;
  yield* coordinator.choicesChanges;
});

/// The output port of a platform that has none (the host): the phone, current.
final class _PhoneOnlyPort implements LocalOutputPort {
  @override
  Future<List<LocalOutput>> outputs() async => const [
    LocalOutput(id: 'phone', route: OutputRoute.phoneSpeaker, isCurrent: true),
  ];

  @override
  Stream<List<LocalOutput>> get changes => const Stream.empty();

  @override
  Future<OutputSwitchOutcome> switchTo(String id) async =>
      OutputSwitchOutcome.failed;
}

/// The Android Nearby devices permission (task 7.21): the activity's prompt on
/// Android, "not required" elsewhere. Nothing reads it until the "Play on"
/// picker opens. Tests override it with a `FakeNearbyDevicesPermissionPort`.
final nearbyDevicesPermissionPortProvider =
    Provider<NearbyDevicesPermissionPort>(
      (ref) => ref.watch(outputPlatformProvider) == OutputPlatform.android
          ? NearbyDevicesPermissionAdapter()
          : const NoNearbyDevicesPermission(),
    );

/// What the "Play on" sheet shows about the Nearby devices permission.
enum NearbyPrompt {
  /// Nothing: allowed, not needed on this platform, no activity to ask
  /// through (PLY-606), or still loading.
  none,

  /// First open without the permission: a one-line reason with Allow and
  /// Not now, before the system prompt.
  explain,

  /// Not now or refused once: one quiet line offers to allow it later.
  offerLater,

  /// Refused so that the system prompt no longer appears: one line explains
  /// it can be allowed in the system settings and opens them.
  openSettings,
}

/// The picker's Nearby devices state and its answers. It asks the platform
/// nothing before the picker reads it, and shows the explanation once: the
/// answer (Allow or Not now) is remembered in the playback settings store.
final nearbyDevicesProvider =
    AsyncNotifierProvider.autoDispose<NearbyDevicesController, NearbyPrompt>(
      NearbyDevicesController.new,
    );

/// Reads and changes [nearbyDevicesProvider].
class NearbyDevicesController extends AsyncNotifier<NearbyPrompt> {
  @override
  Future<NearbyPrompt> build() async {
    final status = await ref.read(nearbyDevicesPermissionPortProvider).status();
    return switch (status) {
      NearbyDevicesStatus.granted ||
      NearbyDevicesStatus.notRequired ||
      NearbyDevicesStatus.unavailable => NearbyPrompt.none,
      NearbyDevicesStatus.deniedForGood => NearbyPrompt.openSettings,
      NearbyDevicesStatus.denied =>
        await _answered() ? NearbyPrompt.offerLater : NearbyPrompt.explain,
    };
  }

  Future<bool> _answered() async {
    try {
      final store = await ref.read(playbackSettingsStoreProvider.future);
      return await store.nearbyDevicesAnswered();
    } on Object catch (error) {
      debugPrint('Nearby devices answer not read: $error');
      return false;
    }
  }

  Future<void> _remember() async {
    try {
      final store = await ref.read(playbackSettingsStoreProvider.future);
      await store.setNearbyDevicesAnswered();
    } on Object catch (error) {
      debugPrint('Nearby devices answer not saved: $error');
    }
  }

  /// Allow: the system prompt. When it is granted the outputs are read again
  /// (Bluetooth names, and the direct switch, need the permission).
  Future<void> allow() async {
    await _remember();
    final status = await ref
        .read(nearbyDevicesPermissionPortProvider)
        .request();
    if (status == NearbyDevicesStatus.granted) {
      ref.invalidate(outputCoordinatorProvider);
    }
    state = AsyncData(switch (status) {
      NearbyDevicesStatus.granted ||
      NearbyDevicesStatus.notRequired ||
      NearbyDevicesStatus.unavailable => NearbyPrompt.none,
      NearbyDevicesStatus.deniedForGood => NearbyPrompt.openSettings,
      NearbyDevicesStatus.denied => NearbyPrompt.offerLater,
    });
  }

  /// Not now: no system prompt, and the explanation is not shown again.
  Future<void> notNow() async {
    await _remember();
    state = const AsyncData(NearbyPrompt.offerLater);
  }

  /// Opens the app's page in the system settings.
  Future<bool> openSettings() =>
      ref.read(nearbyDevicesPermissionPortProvider).openSettings();

  /// Reads the status again, after the listener came back from the settings.
  Future<void> recheck() async {
    final before = state.value;
    final status = await ref.read(nearbyDevicesPermissionPortProvider).status();
    if (status == NearbyDevicesStatus.granted && before != NearbyPrompt.none) {
      ref.invalidate(outputCoordinatorProvider);
      state = const AsyncData(NearbyPrompt.none);
    }
  }
}
