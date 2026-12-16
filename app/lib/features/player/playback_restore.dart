import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

// Restore after process death (task 2.8; spec "Restore after process death").
//
// **When it runs.** [PlaybackRestoreHook] starts [playbackRestoreProvider]
// from a post-frame callback of the first frame, never before it and never
// awaited by anything on the startup path: `bootstrap` and `main` do not
// know about it (`test/startup_test.dart`). The library database it reads
// opens after the first frame anyway (`libraryDatabaseProvider`).
//
// **Every start of the Flutter engine runs it**, which covers both:
//
// - Opening the app (iOS and Android): the last book appears in the mini
//   player, paused at its saved position, so one tap resumes it. Nothing
//   autoplays.
// - Android, the media service starting a killed app without UI: a press
//   on the paused media notification's play button, or a headset or
//   Bluetooth play, binds audio_service's `AudioService`, whose `onCreate`
//   starts a Flutter engine of its own (no activity) that runs `main`. Its
//   `runApp` still produces the warm-up frame (a timer, not a vsync), so
//   the post-frame callback runs there too. audio_service queues the press
//   natively until `AudioService.init` (here, through
//   [mediaSessionProvider]) and the handler keeps it until the engine is
//   attached; then `GolpoAudioHandler.deliverPending` plays the restored
//   book. When the activity opens later it attaches to that same engine.
//   iOS delivers no remote commands to a killed app, so there it is the
//   open path only.
//
// **After a restore** the same services as after `playBook` are live:
// interruptions and becoming noisy ([audioSessionControllerProvider]), the
// media session with its button policy ([mediaSessionProvider]:
// `AudioService.init`, attach, `openLastPlayed`), and the notification
// permission policy, asked at the first play of the restored book (it is
// asked "the first time playback starts", never at launch). Without a
// restored book none of them starts here; `playBook` starts them at the
// first book played, as before (so on iOS the skip labels, which `init`
// fixes, follow the intervals the engine read with the book). One
// exception (Android, PLY-604): when the media service started the process
// without an activity, the audio session and the media session start even
// without a restored book, so the press that woke the app is delivered and
// a press for a book that is gone shows the "Nothing to resume" notice
// (`SystemNotices`).
//
// **Never throws, never blocks**: a failing database, store or platform
// leaves the app usable with no book loaded (logged).

/// The outcome of the restore at startup, started by [PlaybackRestoreHook]
/// after the first frame. Completes with [RestoreOutcome.storeFailed] when
/// the engine or the store cannot be created.
final playbackRestoreProvider = FutureProvider<RestoreOutcome>((ref) async {
  final RestoreOutcome outcome;
  final PlaybackEngine engine;
  try {
    engine = await ref.read(playbackEngineProvider.future);
    final store = await ref.read(playbackStoreProvider.future);
    outcome = await PlaybackRestorer(engine: engine, store: store).restore();
  } on Object catch (error, stack) {
    debugPrint('Playback restore failed: $error\n$stack');
    return RestoreOutcome.storeFailed;
  }
  if (outcome == RestoreOutcome.restored) {
    _askPermissionAtFirstPlay(ref, engine);
    await _startServices(ref);
  } else if (await ref.read(systemNoticesProvider).startedWithoutActivity()) {
    // PLY-604: the media service woke the app with no book to restore
    // (deleted, finished, a missing file): a press on the system's resume
    // card for that book. Connect the session anyway, so the press reaches
    // the handler and the app can say there is nothing to resume.
    await _startServices(ref);
  }
  return outcome;
});

/// Starts the audio session controller and the media session for the
/// restored book, like `playBook` does; each failure is logged and skipped.
Future<void> _startServices(Ref ref) async {
  try {
    await ref.read(audioSessionControllerProvider.future);
  } on Object catch (error, stack) {
    debugPrint('Audio session unavailable after restore: $error\n$stack');
  }
  try {
    await ref
        .read(mediaSessionProvider.future)
        .timeout(mediaSessionConnectTimeout, onTimeout: () => null);
  } on Object catch (error, stack) {
    debugPrint('Media session unavailable after restore: $error\n$stack');
  }
}

/// Asks for the notification permission (the policy decides whether) when
/// the restored book first plays, from the mini player, the notification
/// or a headset; `playBook` asks on its own for a book the user taps.
void _askPermissionAtFirstPlay(Ref ref, PlaybackEngine engine) {
  late final StreamSubscription<PlaybackState> subscription;
  subscription = engine.states.listen((state) {
    if (!state.isPlaying) return;
    unawaited(subscription.cancel());
    unawaited(ref.read(notificationPermissionAskProvider)());
  });
  ref.onDispose(() => unawaited(subscription.cancel()));
}

/// Starts [playbackRestoreProvider] once, after the first frame (see the
/// notes at the top of this file). Placed above the app's content.
class PlaybackRestoreHook extends ConsumerStatefulWidget {
  const PlaybackRestoreHook({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<PlaybackRestoreHook> createState() =>
      _PlaybackRestoreHookState();
}

class _PlaybackRestoreHookState extends ConsumerState<PlaybackRestoreHook> {
  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(playbackRestoreProvider.future));
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
