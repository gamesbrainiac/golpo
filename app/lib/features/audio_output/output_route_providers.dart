import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/audio_output/cast_session_providers.dart';
import 'package:golpo/platform/audio/audio_service_setup.dart';
import 'package:golpo/platform/audio/output_switcher.dart';
import 'package:golpo/platform/audio/route_observer.dart';
import 'package:golpo_core/golpo_core.dart';

// Observation of the current audio output (add-playback task 2.6). Nothing
// here runs before the first frame: the providers are read by the full-screen
// player when it opens and by the media session when the first book plays,
// and the platform is asked only then.

/// The platform's route source: audio_session on Android and iOS, null on the
/// host and desktop (there the route is the phone speaker). Tests override it
/// with a `FakeOutputRouteSource`.
final outputRouteSourceProvider = Provider<OutputRouteSource?>((ref) {
  if (!mediaSessionSupported) return null;
  final source = AudioSessionRouteSource();
  ref.onDispose(() => unawaited(source.dispose()));
  return source;
});

/// Marks deliberate output switches so the noisy-audio handling ignores them
/// (task 7.18); shared by the Android switcher and the audio session adapter.
final deliberateSwitchGuardProvider = Provider<DeliberateSwitchGuard>(
  (ref) => DeliberateSwitchGuard(),
);

/// The local outputs the picker lists (task 7.5 observes them; the switch is
/// the Android system output switcher of task 7.18, a failure on iOS where the
/// route picker view does it): audio_session on Android and iOS, null
/// elsewhere. Tests override it with a `FakeLocalOutputPort`.
final localOutputPortProvider = Provider<LocalOutputPort?>((ref) {
  if (!mediaSessionSupported) return null;
  final switcher = AndroidOutputSwitcher(
    guard: ref.watch(deliberateSwitchGuardProvider),
  );
  final port = AudioSessionLocalOutputPort(switcher: switcher.call);
  ref.onDispose(() => unawaited(port.dispose()));
  return port;
});

/// Where the sound goes: the phone's outputs, and the Cast receiver on top
/// while a session plays (task 7.24).
final currentRouteSourceProvider = Provider<OutputRouteSource?>((ref) {
  final local = ref.watch(outputRouteSourceProvider);
  final session = ref.watch(remotePlaybackSessionProvider);
  return session == null ? local : SessionRouteSource(local, session);
});

/// The current output route: the phone speaker until the platform answers
/// (and always without a platform source), then every change.
final outputRouteProvider = StreamProvider<OutputRoute>((ref) async* {
  final source = ref.watch(currentRouteSourceProvider);
  yield OutputRoute.phoneSpeaker;
  if (source == null) return;
  yield await source.current();
  yield* source.changes;
});

/// The route now, [OutputRoute.phoneSpeaker] while it is loading.
OutputRoute outputRouteOrDefault(AsyncValue<OutputRoute> route) =>
    route.value ?? OutputRoute.phoneSpeaker;

/// Calls [apply] with the route now and after each change, until [ref] is
/// disposed. It reads the route source itself, so no UI listener is needed
/// to keep it running; without a platform source nothing is observed.
void observeOutputRoute(Ref ref, void Function(OutputRoute route) apply) {
  final source = ref.read(currentRouteSourceProvider);
  if (source == null) return;
  var active = true;
  void publish(OutputRoute route) {
    if (active) apply(route);
  }

  final subscription = source.changes.listen(publish);
  ref.onDispose(() {
    active = false;
    unawaited(subscription.cancel());
  });
  unawaited(source.current().then(publish));
}

/// Keeps the iOS lock-screen card's chapter commands in line with the route
/// (spec "iOS lock screen and Control Centre controls"): on while a Bluetooth
/// or wired output is current. [apply] receives the new setting: for the
/// route now and after each change.
void syncChapterCommandsWithRoute(
  Ref ref,
  void Function({required bool chapterCommands}) apply,
) => observeOutputRoute(
  ref,
  (route) => apply(chapterCommands: route.enablesChapterCommands),
);
