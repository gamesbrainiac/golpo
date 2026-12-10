import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/platform/audio/just_audio_backend.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';

import '../../support/library_harness.dart';
import '../../support/player_harness.dart';

ProviderContainer _container() {
  final container = ProviderContainer(overrides: libraryOverrides());
  addTearDown(container.dispose);
  return container;
}

void main() {
  test('the default backend is just_audio and creates nothing yet', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final backend = container.read(audioBackendProvider);
    expect(backend, isA<JustAudioBackend>());
    expect(backend.status, BackendStatus.idle);
    expect(container.read(playbackClockProvider), isA<SystemClock>());
  });

  test('capabilities follow the platform: boost on Android only', () {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(
      ProviderContainer().read(playbackCapabilitiesProvider),
      PlaybackCapabilities.android,
    );
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(
      ProviderContainer().read(playbackCapabilitiesProvider),
      PlaybackCapabilities.ios,
    );
  });

  test('the library database registers the playback feature', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final registry = container.read(libraryFeatureRegistryProvider);
    expect(registry.features.map((f) => f.id), contains(playbackFeatureId));
  });

  test('the engine plays a library book on the injected backend', () async {
    final book = await testLibrary.addBook('Dune', percent: 50);
    final container = _container();
    final engine = await container.read(playbackEngineProvider.future);
    expect(engine.volumeBoostAvailable, isTrue, reason: 'tests run as Android');

    await container.read(playBookProvider)(book.id);
    await pumpEventQueue();
    final backend = testPlayer.backend;
    expect(backend.callsNamed('load'), hasLength(1));
    expect(backend.callsNamed('play'), hasLength(1));
    expect(engine.state.status, PlaybackStatus.playing);
    expect(engine.state.position, const Duration(minutes: 30));
  });

  test(
    'settings are stored in playback_settings and survive a new scope',
    () async {
      final first = _container();
      final engine = await first.read(playbackEngineProvider.future);
      await engine.setSkipBackInterval(const Duration(seconds: 30));

      final again = _container();
      final store = await again.read(playbackSettingsStoreProvider.future);
      expect(await store.skipBack(), const Duration(seconds: 30));
    },
  );

  test('the engine state provider follows the engine', () async {
    final book = await testLibrary.addBook('Dune');
    final container = _container();
    final states = <PlaybackStatus>[];
    container.listen(
      playbackStateProvider,
      (_, next) => states.add(next.value?.status ?? PlaybackStatus.idle),
      fireImmediately: true,
    );
    final engine = await container.read(playbackEngineProvider.future);
    await engine.load(book.id);
    await pumpEventQueue();
    expect(states.last, PlaybackStatus.ready);
  });

  test('disposing the scope disposes the engine', () async {
    final container = ProviderContainer(overrides: libraryOverrides());
    final engine = await container.read(playbackEngineProvider.future);
    var closed = false;
    engine.states.listen(null, onDone: () => closed = true);
    container.dispose();
    await pumpEventQueue();
    expect(closed, isTrue);
  });

  test('the first play asks for the notification permission once and never '
      'waits for the answer', () async {
    final book = await testLibrary.addBook('Dune');
    final permission = testPlayer.permission
      ..current = NotificationPermissionStatus.denied
      ..holdPrompt = true;
    final container = _container();
    final engine = await container.read(playbackEngineProvider.future);

    await container.read(playBookProvider)(book.id);
    await pumpEventQueue();
    expect(permission.requests, 1);
    expect(permission.promptOpen, isTrue);
    expect(engine.state.status, PlaybackStatus.playing);

    // The user refuses: the book goes on, and a later play does not ask.
    permission.respond(NotificationPermissionStatus.denied);
    await engine.pause();
    await container.read(playBookProvider)(book.id);
    await pumpEventQueue();
    expect(permission.requests, 1);
    expect(engine.state.status, PlaybackStatus.playing);
  });

  test('on the host there is no audio session and books still play', () async {
    final book = await testLibrary.addBook('Dune');
    final container = _container();
    expect(container.read(audioSessionPortProvider), isNull);
    await container.read(playBookProvider)(book.id);
    await pumpEventQueue();
    expect(await container.read(audioSessionControllerProvider.future), isNull);
    final engine = await container.read(playbackEngineProvider.future);
    expect(engine.state.status, PlaybackStatus.playing);
  });

  test('playing a book configures and activates the audio session, and a '
      'call pauses it', () async {
    final book = await testLibrary.addBook('Dune');
    final session = FakeAudioSessionPort();
    final container = ProviderContainer(
      overrides: [
        ...libraryOverrides(),
        audioSessionPortProvider.overrideWithValue(session),
      ],
    );
    addTearDown(container.dispose);
    final store = await container.read(playbackSettingsStoreProvider.future);
    await store.setMixWithOthers(on: true);

    await container.read(playBookProvider)(book.id);
    await pumpEventQueue();
    final engine = await container.read(playbackEngineProvider.future);
    expect(engine.state.status, PlaybackStatus.playing);
    expect(session.activations, 1);
    expect(session.settings.mixWithOthers, isTrue);

    session.beginInterruption(InterruptionKind.pause);
    final controller = await container.read(
      audioSessionControllerProvider.future,
    );
    await pumpEventQueue();
    await controller!.idle;
    expect(engine.state.status, PlaybackStatus.paused);

    await controller.setMixWithOthers(on: false);
    expect(session.settings.mixWithOthers, isFalse);
    expect(await store.mixWithOthers(), isFalse);
  });
}
