import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/platform/audio/audio_service_setup.dart';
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

/// The local outputs the picker lists (task 7.5 observes them; the switch is
/// the seam of task 7.18): audio_session on Android and iOS, null elsewhere.
/// Tests override it with a `FakeLocalOutputPort`.
final localOutputPortProvider = Provider<LocalOutputPort?>((ref) {
  if (!mediaSessionSupported) return null;
  final port = AudioSessionLocalOutputPort();
  ref.onDispose(() => unawaited(port.dispose()));
  return port;
});

/// The current output route: the phone speaker until the platform answers
/// (and always without a platform source), then every change.
final outputRouteProvider = StreamProvider<OutputRoute>((ref) async* {
  final source = ref.watch(outputRouteSourceProvider);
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
  final source = ref.read(outputRouteSourceProvider);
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
