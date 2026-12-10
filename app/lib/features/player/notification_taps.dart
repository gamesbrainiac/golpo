import 'dart:async';

import 'package:audio_service/audio_service.dart' as svc;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/player/playback_restore.dart';
import 'package:golpo/features/player/player_navigation.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/platform/audio/audio_service_setup.dart';

// Tap to open (task 2.11; spec "System media controls", "Tap opens the
// player"). Tapping the body of the media notification, or of the lock-screen
// card, starts MainActivity with audio_service's click action (the service
// builds that PendingIntent from the activity class it was configured with,
// and `androidNotificationClickStartsActivity` is on). The activity is
// `singleTop`, so a running one receives the click through `onNewIntent` and
// a new one gets it as its launch intent; the plugin reports both to Dart as
// `AudioService.notificationClicked` once `AudioService.init` ran. That is
// after a process death too: the restore loads the book, then
// `mediaSessionProvider` runs `init`, and the plugin delivers the click it
// queued natively, so by the time the stream fires the book is loaded.

/// Each tap on the media notification or lock-screen card. Only clicks, not
/// the activity's other launches; empty where there is no media session
/// (host tests, desktop). Tests override it with their own stream.
final notificationClicksProvider = Provider<Stream<void>>((ref) {
  if (!mediaSessionSupported) return const Stream<void>.empty();
  return svc.AudioService.notificationClicked
      .where((clicked) => clicked)
      .map<void>((_) {});
});

/// Opens the full-screen player on [router] for each notification tap while
/// a book is loaded. Returns the subscription; cancel it when the router is
/// disposed.
///
/// A tap with no book loaded (the last book was deleted, or the restore
/// found nothing) does nothing. A tap while the player is open or opening
/// does not stack a second one ([showPlayerRoute]). Never throws.
StreamSubscription<void> openPlayerOnNotificationTaps(
  WidgetRef ref,
  GoRouter router,
) {
  return ref
      .read(notificationClicksProvider)
      .listen((_) => unawaited(_open(ref, router)));
}

Future<void> _open(WidgetRef ref, GoRouter router) async {
  try {
    // A tap that woke the app: the restore (which loaded the book) is
    // finished before the plugin hands the click over, but waiting for it
    // costs nothing when it is.
    if (ref.read(playbackRestoreProvider.exists)) {
      await ref.read(playbackRestoreProvider.future);
    }
    final engine = await ref.read(playbackEngineProvider.future);
    if (engine.state.bookId == null) return;
    showPlayerRoute(router);
  } on Object catch (error, stack) {
    debugPrint('Notification tap could not open the player: $error\n$stack');
  }
}
