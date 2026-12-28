import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/companion_text/companion_text_composition.dart'
    show logCompanionTextProblem;
import 'package:golpo/features/library/import/import_lifecycle.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/sleep_timer_providers.dart';
import 'package:golpo/features/settings/listening_controller.dart';
import 'package:golpo/platform/listening/speech_window_recogniser_provider.dart';
import 'package:golpo_core/golpo_core.dart';

// What the Text tab's listening reads from the app (locate-by-listening task
// 6.2): the switch, playback, the sleep timer and the life cycle go into one
// `ListeningService` per open reader. While the switch is off there is no
// service, so nothing is watched and nobody is asked anything.

/// Playback as the engine reports it: the listening service needs the files
/// and the timeline, not only the position. Tests replace it.
final listeningPlaybackProvider = Provider.autoDispose<PlaybackState?>(
  (ref) => ref.watch(playbackStateProvider).value,
);

/// The state of the sleep timer, asked when a pause is judged. Tests replace
/// it.
final listeningSleepTimerProvider = FutureProvider<SleepTimerState Function()>((
  ref,
) async {
  final timer = await ref.watch(sleepTimerProvider.future);
  return () => timer.state;
});

/// The audio files the device refused, for as long as the app runs.
final _unsuitableFilesProvider = Provider<Set<String>>((ref) => {});

/// The listening service of [bookId]'s reader; null while the switch is off
/// or when it cannot be had (logged). Ends its recognition when it goes.
final listeningServiceProvider = FutureProvider.autoDispose
    .family<ListeningService?, String>((ref, bookId) async {
      if (!ref.watch(listeningEnabledProvider)) return null;
      var gone = false;
      ref.onDispose(() => gone = true);
      try {
        final database = await ref.watch(libraryDatabaseProvider.future);
        if (gone) return null;
        final sleep = await ref.watch(listeningSleepTimerProvider.future);
        if (gone) return null;
        final service = ListeningService(
          bookId: bookId,
          recogniser: ref.watch(speechWindowRecogniserProvider),
          database: database,
          sleepTimer: sleep,
          clock: ref.watch(playbackClockProvider),
          onProblem: logCompanionTextProblem,
          attempts: ref.watch(listeningAttemptLogProvider),
          unsuitableFiles: ref.watch(_unsuitableFilesProvider),
          timeLimit: ref.watch(listeningOnAndroidProvider)
              ? ListeningPolicy.timeLimitAndroid
              : ListeningPolicy.timeLimit,
        )..enabled = true;
        ref
          ..onDispose(() => unawaited(service.dispose()))
          ..listen(
            appLifecycleProvider,
            (_, state) => service.foreground = !isAway(state),
            fireImmediately: true,
          )
          ..listen(
            listeningPlaybackProvider,
            (_, state) => service.playbackChanged(state),
            fireImmediately: true,
          );
        return service;
      } on Object catch (e) {
        logCompanionTextProblem('Listening is not available', e);
        return null;
      }
    });
