import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/audio_output/cast_session_providers.dart';
import 'package:golpo/features/audio_output/output_route_providers.dart';
import 'package:golpo/features/downloads/downloads_options.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/player/library_first_book_source.dart';
import 'package:golpo/features/player/recap/recap_reading.dart';
import 'package:golpo/features/player/sleep_timer_providers.dart';
import 'package:golpo/platform/audio/audio_player_port.dart';
import 'package:golpo/platform/audio/audio_service_setup.dart';
import 'package:golpo/platform/audio/audio_session_adapter.dart';
import 'package:golpo/platform/audio/golpo_audio_handler.dart';
import 'package:golpo/platform/audio/just_audio_backend.dart';
import 'package:golpo/platform/audio/linked_files_player.dart';
import 'package:golpo/platform/audio/notification_permission_adapter.dart';
import 'package:golpo/platform/audio/spoken_audio_session.dart';
import 'package:golpo/platform/audio/system_notices.dart';
import 'package:golpo/platform/documents/document_access_provider.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';

// Riverpod wiring of the playback engine (golpo_core) to the app.
//
// Ownership: the scope owns the backend (audioBackendProvider disposes it)
// and the engine (playbackEngineProvider disposes it); the engine never
// disposes the backend. Nothing here runs before the first frame: the engine
// waits for the library database, which waits for the first frame, and the
// just_audio player and the audio session are created only by the first
// load (see JustAudioBackend).
//
// Media session (task 2.3): the scope keeps owning the one player and the
// one engine; the audio_service handler (GolpoAudioHandler) is attached to
// that engine by mediaSessionProvider when the first book is played, and
// forwards notification, lock-screen and headset commands to it. The
// Flutter engine (and this scope) outlives the activity while the service
// plays, so the UI and the media controls always drive the same engine.
//
// Tests override audioBackendProvider (FakeAudioBackend),
// playbackClockProvider (FakeClock), playbackFileExistsProvider and, to
// observe the media session, mediaSessionConnectorProvider. On the host the
// default connector does nothing.

/// Makes the platform player. On iOS it also opens linked files, which
/// AVPlayer cannot by their address (add-library design L11); ExoPlayer opens
/// `content:` addresses itself.
AudioPlayerPort platformAudioPlayer() =>
    defaultTargetPlatform == TargetPlatform.iOS
    ? LinkedFilesPlayer(JustAudioPlayerPort(android: false))
    : JustAudioPlayerPort(
        android: defaultTargetPlatform == TargetPlatform.android,
      );

/// The platform audio backend: just_audio. Disposed with the scope. The
/// audio session adapter, where there is one, configures the session at the
/// first load.
final audioBackendProvider = Provider<AudioBackend>((ref) {
  final session = ref.watch(audioSessionPortProvider);
  final backend = JustAudioBackend(
    createPlayer: platformAudioPlayer,
    configureSession: session is AudioSessionAdapter
        ? session.prepare
        : configureSpokenAudioSession,
  );
  ref.onDispose(() => unawaited(backend.dispose()));
  return backend;
});

/// Wall time and timers for the engine (saves, smart rewind).
final playbackClockProvider = Provider<Clock>((ref) => const SystemClock());

/// What the platform supports: volume boost on Android only.
final playbackCapabilitiesProvider = Provider<PlaybackCapabilities>((ref) {
  return !kIsWeb && defaultTargetPlatform == TargetPlatform.android
      ? PlaybackCapabilities.android
      : PlaybackCapabilities.ios;
});

/// Tells whether a book file exists on disk (the book source reports
/// missing files before the player tries them).
final playbackFileExistsProvider = Provider<FileExists>(
  (ref) =>
      (path) => File(path).exists(),
);

/// The global playback settings (`playback_settings`).
final playbackSettingsStoreProvider = FutureProvider<PlaybackSettingsStore>((
  ref,
) async {
  return DriftPlaybackSettingsStore(
    await ref.watch(libraryDatabaseProvider.future),
  );
});

/// Positions, speeds and pause times, over the library's progress store.
final playbackStoreProvider = FutureProvider<PlaybackStore>((ref) async {
  return ProgressPlaybackStore(await ref.watch(progressStoreProvider.future));
});

/// Library books as playable files under the storage root.
final libraryBookSourceProvider = FutureProvider<BookSource>((ref) async {
  return LibraryBookSource(
    await ref.watch(libraryRepositoryProvider.future),
    await ref.watch(storageResolverProvider.future),
    fileExists: ref.watch(playbackFileExistsProvider),
    documents: ref.watch(documentAccessProvider),
  );
});

/// What the player opens books from: a book still downloading plays from its
/// staging folder, with the files that completed so far (add-search-and-
/// downloads task 3.21); every other book comes from the library. Follows the
/// scope's one observed download store, so it sees what the manager writes.
final bookSourceProvider = FutureProvider<BookSource>((ref) async {
  final library = await ref.watch(libraryBookSourceProvider.future);
  final store = await ref.watch(downloadsObservedStoreProvider.future);
  final paths = await ref.watch(downloadPathsProvider.future);
  final downloads = DownloadBookSource(
    store: store,
    changes: store.changes,
    paths: paths,
    fileSystem: const IoImportFileSystem(),
    clock: ref.watch(playbackClockProvider),
    library: library,
  );
  final source = LibraryFirstBookSource(library: library, downloads: downloads);
  ref.onDispose(() => unawaited(source.dispose()));
  return source;
});

/// The one playback engine, created once the library database is ready and
/// disposed with the scope (which saves the position first).
final playbackEngineProvider = FutureProvider<PlaybackEngine>((ref) async {
  final store = await ref.watch(playbackStoreProvider.future);
  final source = await ref.watch(bookSourceProvider.future);
  final settings = await ref.watch(playbackSettingsStoreProvider.future);
  final bookmarks = await ref.watch(bookmarkServiceProvider.future);
  // The queue is kept across restarts in the library database (PLY-315).
  final queue = PlayQueue(
    store: DriftPlayQueueStore(await ref.watch(libraryDatabaseProvider.future)),
  );
  await queue.restore();
  // Android: the way to a Cast speaker (task 7.24). The session lives as long
  // as the engine, and a speaker that an earlier run left playing is stopped
  // before the phone makes a sound.
  final session = ref.watch(remotePlaybackSessionProvider);
  final leftover = ref.watch(leftoverSessionGuardProvider);
  unawaited(leftover?.start());
  final engine = PlaybackEngine(
    queue: queue,
    bookmarks: bookmarks,
    backend:
        ref.watch(outputAudioBackendProvider) ??
        ref.watch(audioBackendProvider),
    store: store,
    source: source,
    clock: ref.watch(playbackClockProvider),
    settings: settings,
    capabilities: ref.watch(playbackCapabilitiesProvider),
    activateSession: activationFor(
      session,
      leftover,
      ref.watch(audioSessionPortProvider)?.activate,
    ),
  );
  ref.onDispose(() => unawaited(engine.dispose()));
  return engine;
});

/// The engine's state for the UI: [PlaybackState.initial] until the engine
/// exists, then every change. Its speed is the one that is heard: a Cast
/// speaker may play slower than the listener chose ([heardStates]).
final playbackStateProvider = StreamProvider<PlaybackState>((ref) async* {
  final engine = await ref.watch(playbackEngineProvider.future);
  final session = ref.watch(remotePlaybackSessionProvider);
  if (session == null) {
    yield engine.state;
    yield* engine.states;
  } else {
    yield heardState(engine.state, session.state);
    yield* heardStates(engine, session);
  }
});

/// Bookmark rules over the library's bookmarks (the library database opened
/// with the `playback` feature registered). Used by the media notification's
/// Add bookmark action, which may run with no UI.
final bookmarkServiceProvider = FutureProvider<BookmarkService>((ref) async {
  final db = await ref.watch(libraryDatabaseProvider.future);
  return BookmarkService(
    DriftBookmarkStore(db),
    clock: ref.watch(playbackClockProvider),
  );
});

/// The Android notices of the media service (PLY-604; overridable in tests).
final systemNoticesProvider = Provider<SystemNotices>((ref) => SystemNotices());

/// How the media session is connected to the engine (overridable in tests).
final mediaSessionConnectorProvider = Provider<MediaSessionConnector>(
  (ref) => connectAudioService,
);

/// The audio_service handler attached to the engine, or null where there is
/// no media session. Created by the launcher at the first book played (never
/// at startup); detached when the scope goes away.
final mediaSessionProvider = FutureProvider<GolpoAudioHandler?>((ref) async {
  final engine = await ref.watch(playbackEngineProvider.future);
  final handler = await ref.watch(mediaSessionConnectorProvider)(engine);
  // Task 2.5: a play button with no book loaded starts the last listened one.
  handler?.openLastPlayed = ref.read(playLastPlayedBookProvider);
  // Task 2.11: the notification's Add bookmark works with no UI, through the
  // same service as the bookmark list; the output route is shown in the
  // Android notification.
  handler?.addBookmark = (bookId, positionMs) async =>
      (await ref.read(bookmarkServiceProvider.future)).add(bookId, positionMs);
  // PLY-604: a play press that woke the app (the system's resume card) and
  // found its book gone says so instead of doing nothing.
  final notices = ref.read(systemNoticesProvider);
  final leftover = ref.read(leftoverSessionGuardProvider);
  handler?.onWakePlayFailed = () async {
    // The book is there; the play waits for a speaker (task 7.24).
    if (leftover?.blocked ?? false) return;
    await notices.nothingToResume();
  };
  handler?.shareArtwork = ref.read(systemNoticesProvider).shareArtwork;
  // SUM-401: a pause while a summary is read aloud means silence.
  handler?.silenceVoice = () =>
      ref.read(recapReadingProvider.exists) &&
      ref.read(recapReadingProvider.notifier).silence();
  // Task 4.7: the sleep timer runs beside the engine with no UI.
  // It never holds the session back: the timer attaches when it exists.
  if (handler != null) {
    unawaited(
      ref
          .read(sleepTimerProvider.future)
          .then<void>((timer) => handler.sleepTimer = timer)
          .catchError((Object _) {}),
    );
  }
  if (handler != null && handler.platform == MediaSessionPlatform.android) {
    observeOutputRoute(ref, handler.updateRoute);
  }
  // Task 7.24: the platform's scrubber runs at the speed of the speaker.
  final session = ref.read(remotePlaybackSessionProvider);
  if (handler != null && session != null) {
    handler.playedSpeed = (chosen) => session.state.shownSpeed(chosen);
    final changes = session.changes.listen((_) => handler.refreshSpeed());
    ref.onDispose(() => unawaited(changes.cancel()));
  }
  // Task 2.8: a press that started the app (queued before the engine was
  // attached) runs now.
  unawaited(handler?.deliverPending());
  // Task 2.6: iOS chapter commands follow the output route.
  if (handler != null && handler.platform == MediaSessionPlatform.ios) {
    syncChapterCommandsWithRoute(ref, ({required chapterCommands}) {
      handler.updateChapterCommands(chapterCommands);
    });
  }
  ref.onDispose(() {
    handler?.openLastPlayed = null;
    handler?.addBookmark = null;
    handler?.onWakePlayFailed = null;
    handler?.shareArtwork = null;
    handler?.silenceVoice = null;
    handler?.sleepTimer = null;
    handler?.playedSpeed = null;
    unawaited(handler?.detach());
  });
  return handler;
});

/// How long the launcher waits for the media session before it plays anyway.
const mediaSessionConnectTimeout = Duration(seconds: 3);

/// Opens [bookId] in the player and starts it, through the one launcher
/// ([playbackLauncherProvider]); kept for the media button and older
/// callers. Errors end up in the engine's state, never thrown.
Future<void> playBook(Ref ref, String bookId) async {
  final launcher = await ref.read(playbackLauncherProvider.future);
  await launcher.open(bookId);
}

/// What runs after a load and before every play the launcher starts: the
/// notification permission prompt (task 2.7; first play only, beside
/// playback, which never waits for the answer), the audio session controller
/// (task 2.4) and the media session (once; so the first `playing` state
/// starts the foreground service and the notification). A media session
/// that is slow or failing never keeps the book from playing.
Future<void> _beforePlay(Ref ref) async {
  unawaited(ref.read(notificationPermissionAskProvider)());
  await ref.read(audioSessionControllerProvider.future);
  await ref
      .read(mediaSessionProvider.future)
      .timeout(mediaSessionConnectTimeout, onTimeout: () => null);
}

/// The one way books are opened, resumed and unloaded (add-playback task
/// 3.12): the library's `bookLauncherProvider`, [playBookProvider] and the
/// media button all go through it, so overlapping requests resolve to the
/// newest one.
final playbackLauncherProvider = FutureProvider<PlaybackBookLauncher>((
  ref,
) async {
  final engine = await ref.watch(playbackEngineProvider.future);
  final source = await ref.watch(bookSourceProvider.future);
  return PlaybackBookLauncher(
    engine: engine,
    source: source,
    beforePlay: () => _beforePlay(ref),
  );
});

/// The platform notification permission (task 2.7): the Android 13 prompt
/// through `MainActivity`; "not required" elsewhere. Tests may override it
/// with a `FakeNotificationPermissionPort`.
final notificationPermissionPortProvider = Provider<NotificationPermissionPort>(
  (ref) {
    return NotificationPermissionAdapter();
  },
);

/// Asks for the notification permission when the policy says so (first play
/// on a platform that requires it, never asked before). Never throws; used
/// by the launcher without awaiting the answer.
final notificationPermissionAskProvider = Provider<Future<void> Function()>((
  ref,
) {
  return () async {
    try {
      final settings = await ref.read(playbackSettingsStoreProvider.future);
      await NotificationPermissionPolicy(
        port: ref.read(notificationPermissionPortProvider),
        settings: settings,
      ).askOnFirstPlay();
    } on Object catch (error, stack) {
      debugPrint('Notification permission unavailable: $error\n$stack');
    }
  };
});

/// What a play button with no book loaded does (task 2.5): open the most
/// recently listened book and play it; nothing when there is none.
final playLastPlayedBookProvider = Provider<Future<void> Function()>((ref) {
  return () async {
    final store = await ref.read(playbackStoreProvider.future);
    final id = await store.lastPlayedBookId();
    if (id != null) await playBook(ref, id);
  };
});

/// Opens a book in the player and plays it ([playBook], through the
/// launcher). The Library tab uses `bookLauncherProvider` instead.
final playBookProvider = Provider<Future<void> Function(String bookId)>((ref) {
  return (bookId) => playBook(ref, bookId);
});

/// The platform audio session (task 2.4): audio_session on Android and iOS,
/// null on the host and desktop (no session: the engine plays without
/// activating one). Tests may override it with a `FakeAudioSessionPort`.
final audioSessionPortProvider = Provider<AudioSessionPort?>((ref) {
  if (!mediaSessionSupported) return null;
  final adapter = AudioSessionAdapter(
    switchGuard: ref.watch(deliberateSwitchGuardProvider),
  );
  ref.onDispose(() => unawaited(adapter.dispose()));
  return adapter;
});

/// Interruptions, becoming noisy and the mixing setting, applied to the one
/// engine; null without an audio session. Started by the launcher at the
/// first book played (it reads the mixing setting and configures the
/// session); the playback settings screen changes mixing through
/// [AudioSessionController.setMixWithOthers].
final audioSessionControllerProvider = FutureProvider<AudioSessionController?>((
  ref,
) async {
  final port = ref.watch(audioSessionPortProvider);
  if (port == null) return null;
  final engine = await ref.watch(playbackEngineProvider.future);
  final settings = await ref.watch(playbackSettingsStoreProvider.future);
  final session = ref.watch(remotePlaybackSessionProvider);
  final controller = AudioSessionController(
    engine: engine,
    port: port,
    settings: settings,
    playsElsewhere: session == null ? null : () => session.state.isRemote,
  );
  ref.onDispose(() => unawaited(controller.dispose()));
  await controller.start();
  return controller;
});
