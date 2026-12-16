import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/audio_output/output_route_providers.dart';
import 'package:golpo/platform/audio/audio_service_setup.dart';
import 'package:golpo/platform/audio/system_volume_port.dart';
import 'package:golpo_core/golpo_core.dart';

// What the "Play on" picker (add-playback task 7.4) reads: the outputs from
// the coordinator, the system volume and the iOS system route picker. Nothing
// here runs until the picker opens.

/// The platform whose rules the rows follow: iOS lists the current route,
/// "This phone" and Cast; everything else lists every local output.
final outputPlatformProvider = Provider<OutputPlatform>(
  (ref) => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS
      ? OutputPlatform.ios
      : OutputPlatform.android,
);

/// The Cast transport, null until the real `CastClient` arrives (task 7.8,
/// which overrides this with it); tests override it with a fake transport.
final remoteTransportProvider = Provider<RemoteTransport?>((ref) => null);

/// The system media volume: the platform channel on Android and iOS (only
/// Android answers it yet), none elsewhere. Tests override it with a fake.
final systemVolumePortProvider = Provider<SystemVolumePort?>(
  (ref) => mediaSessionSupported ? ChannelSystemVolumePort() : null,
);

/// Opens the iOS system route picker and answers whether it did. The real
/// one is the `AVRoutePickerView` platform view of task 7.6, which replaces
/// the button; until then it cannot open and the picker says where to look.
final systemRoutePickerOpenerProvider = Provider<Future<bool> Function()>(
  (ref) =>
      () async => false,
);

/// The picker's model, started: the local outputs (the phone alone where the
/// platform has no port) and the Cast devices of [remoteTransportProvider].
final outputCoordinatorProvider = FutureProvider.autoDispose<OutputCoordinator>(
  (ref) async {
    final coordinator = DefaultOutputCoordinator(
      platform: ref.watch(outputPlatformProvider),
      local: ref.watch(localOutputPortProvider) ?? _PhoneOnlyPort(),
      remote: ref.watch(remoteTransportProvider),
    );
    ref.onDispose(() => unawaited(coordinator.dispose()));
    await coordinator.start();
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
