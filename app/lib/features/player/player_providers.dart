import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/platform/audio/just_audio_backend.dart';
import 'package:golpo_core/golpo_core.dart';

// Riverpod wiring of the playback engine (golpo_core) to the app.
//
// Ownership: the scope owns the backend (audioBackendProvider disposes it)
// and the engine (playbackEngineProvider disposes it); the engine never
// disposes the backend. Nothing here runs before the first frame: the engine
// waits for the library database, which waits for the first frame, and the
// just_audio player and the audio session are created only by the first
// load (see JustAudioBackend). Task 2.3 (audio_service handler) is expected
// to move the backend and engine into the handler and make these providers
// read them from there.
//
// Tests override audioBackendProvider (FakeAudioBackend),
// playbackClockProvider (FakeClock) and playbackFileExistsProvider.

/// The platform audio backend: just_audio. Disposed with the scope.
final audioBackendProvider = Provider<AudioBackend>((ref) {
  final backend = JustAudioBackend();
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
final bookSourceProvider = FutureProvider<BookSource>((ref) async {
  return LibraryBookSource(
    await ref.watch(libraryRepositoryProvider.future),
    await ref.watch(storageResolverProvider.future),
    fileExists: ref.watch(playbackFileExistsProvider),
  );
});

/// The one playback engine, created once the library database is ready and
/// disposed with the scope (which saves the position first).
final playbackEngineProvider = FutureProvider<PlaybackEngine>((ref) async {
  final store = await ref.watch(playbackStoreProvider.future);
  final source = await ref.watch(bookSourceProvider.future);
  final settings = await ref.watch(playbackSettingsStoreProvider.future);
  final engine = PlaybackEngine(
    backend: ref.watch(audioBackendProvider),
    store: store,
    source: source,
    clock: ref.watch(playbackClockProvider),
    settings: settings,
    capabilities: ref.watch(playbackCapabilitiesProvider),
  );
  ref.onDispose(() => unawaited(engine.dispose()));
  return engine;
});

/// The engine's state for the UI: [PlaybackState.initial] until the engine
/// exists, then every change.
final playbackStateProvider = StreamProvider<PlaybackState>((ref) async* {
  final engine = await ref.watch(playbackEngineProvider.future);
  yield engine.state;
  yield* engine.states;
});

/// Opens [bookId] in the player and starts it: `load` then `play`. Errors
/// end up in the engine's state, never thrown.
Future<void> playBook(Ref ref, String bookId) async {
  final engine = await ref.read(playbackEngineProvider.future);
  await engine.load(bookId);
  await engine.play();
}

/// What a Library row tap does: open the book in the player and play it.
/// `bookTapHandlerProvider` (library_data.dart) delegates to this.
final playBookProvider = Provider<Future<void> Function(String bookId)>((ref) {
  return (bookId) => playBook(ref, bookId);
});
