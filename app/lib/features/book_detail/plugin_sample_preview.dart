/// The sample preview player of the plugin book detail screen (task SRD-211
/// of add-search-and-downloads; spec "Sample playback").
///
/// **How the bytes are loaded.** The gateway has already checked `sampleUrl`
/// (HTTPS, no user info, host on the plugin's `permissions.network`
/// allowlist) and drops it otherwise. This player checks it AGAIN against the
/// plugin's allowlist before it is ever offered, then hands that URL to a
/// SECOND, private [AudioBackend] (just_audio streams it). It never goes
/// through the book engine, queue, saved position, history or bookmarks, and
/// it is not attached to the media session, so no notification or now-playing
/// card appears for it.
///
/// The audio player resolves names and follows redirects itself. For a plugin
/// that may contact any website no list limits that, so its sample is never
/// streamed: the plugin host downloads it under its own rules ([SampleLoader])
/// and the player gets the file, which is deleted when the sample ends.
///
/// **Rules.** Starting pauses the book if it is playing and never resumes it
/// afterwards (the spec is silent). The sample stops on [stop], [dispose]
/// (leaving the screen), [appHidden], and when the book starts playing. A
/// failure to load shows "Sample unavailable" and leaves the book paused.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/platform/audio/audio_session_adapter.dart';
import 'package:golpo/platform/audio/just_audio_backend.dart';
import 'package:golpo/platform/audio/spoken_audio_session.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart'
    show PluginHostReady, SampleFetcher;

/// What the sample control shows.
enum SamplePhase {
  /// Not started (or ended, or stopped).
  idle,

  /// Pausing the book and opening the stream.
  loading,

  /// Sound is on.
  playing,

  /// Paused by the user.
  paused,

  /// The sample could not be played.
  failed,
}

/// The state of the preview player.
@immutable
final class SampleState {
  const SampleState(this.phase, {this.position = Duration.zero, this.duration});

  static const idle = SampleState(SamplePhase.idle);

  final SamplePhase phase;
  final Duration position;

  /// The decoded length, once known.
  final Duration? duration;

  /// Whether a sample is loaded (the control shows Stop and the time).
  bool get active =>
      phase == SamplePhase.loading ||
      phase == SamplePhase.playing ||
      phase == SamplePhase.paused;

  @override
  bool operator ==(Object other) =>
      other is SampleState &&
      other.phase == phase &&
      other.position == position &&
      other.duration == duration;

  @override
  int get hashCode => Object.hash(phase, position, duration);
}

/// How the preview player reaches the book player.
abstract interface class SampleBookGate {
  /// Pauses the book if it is playing (a no-op otherwise); never resumes.
  Future<void> pauseBook();

  /// True each time the book is playing, false when it is not.
  Stream<bool> get bookPlaying;
}

/// The gate over the app's one playback engine.
final class EngineBookGate implements SampleBookGate {
  const EngineBookGate(this._engine);
  final PlaybackEngine _engine;

  @override
  Future<void> pauseBook() async {
    if (_engine.state.isPlaying) await _engine.pause();
  }

  @override
  Stream<bool> get bookPlaying =>
      _engine.states.map((s) => s.isPlaying).distinct();
}

/// Whether [url] may be offered: HTTPS and on [allowlist]. The gateway
/// already guarantees this; the second check keeps an off-allowlist address
/// from ever reaching the audio backend.
bool sampleUrlAllowed(Uri? url, DomainAllowlist? allowlist) =>
    url != null &&
    allowlist != null &&
    url.scheme == 'https' &&
    allowlist.allowsUri(url);

/// Downloads a sample to a temporary file; null when it was refused, failed
/// or cancelled.
typedef SampleLoader = Future<File?> Function(Uri url, Future<void> cancelled);

/// One preview player; owned by the sample control of one open screen.
final class SamplePreview {
  SamplePreview({
    required AudioBackend Function() backendFactory,
    required SampleBookGate gate,
  }) : _factory = backendFactory,
       _gate = gate {
    _bookSub = gate.bookPlaying.listen((playing) {
      // The book started (the user pressed play elsewhere): the sample ends.
      if (playing && !_starting && state.value.active) unawaited(stop());
    });
  }

  final AudioBackend Function() _factory;
  final SampleBookGate _gate;

  /// The downloaded sample being played, and what stops a download.
  File? _file;
  Completer<void>? _download;
  StreamSubscription<bool>? _bookSub;
  AudioBackend? _backend;
  final _subs = <StreamSubscription<Object?>>[];
  bool _starting = false;
  bool _disposed = false;
  int _generation = 0;

  /// The current state; listen to it to rebuild.
  final ValueNotifier<SampleState> state = ValueNotifier(SampleState.idle);

  void _set(SampleState s) {
    if (!_disposed && state.value != s) state.value = s;
  }

  /// Starts [url] from the beginning (also the retry after a failure). With
  /// a [loader] the sample is downloaded first and never streamed.
  Future<void> play(Uri url, {SampleLoader? loader}) async {
    if (_disposed || _starting) return;
    final generation = ++_generation;
    _starting = true;
    await _release();
    _set(const SampleState(SamplePhase.loading));
    try {
      await _gate.pauseBook();
      if (_cancelled(generation)) return;
      var source = url.toString();
      if (loader != null) {
        final cancel = _download = Completer<void>();
        final file = await loader(url, cancel.future);
        if (_cancelled(generation)) {
          if (file != null) unawaited(SampleFetcher.discard(file));
          return;
        }
        if (file == null) {
          await _fail(generation);
          return;
        }
        _file = file;
        source = file.path;
      }
      final backend = _backend = _factory();
      _subs
        ..add(backend.statuses.listen((s) => _onStatus(generation, s)))
        ..add(
          backend.positions.listen((p) {
            if (generation != _generation) return;
            _set(
              SampleState(
                state.value.phase,
                position: p,
                duration: state.value.duration,
              ),
            );
          }),
        )
        ..add(
          backend.durations.listen((d) {
            if (generation != _generation) return;
            _set(
              SampleState(
                state.value.phase,
                position: state.value.position,
                duration: d.duration,
              ),
            );
          }),
        );
      await backend.load([BackendSource(source)]);
      if (_cancelled(generation)) return;
      if (backend.status.phase == BackendPhase.failed) {
        await _fail(generation);
        return;
      }
      await backend.play();
      if (_cancelled(generation)) return;
      if (backend.status.phase == BackendPhase.failed) {
        await _fail(generation);
      } else {
        _set(const SampleState(SamplePhase.playing));
      }
    } on Object {
      if (!_cancelled(generation)) await _fail(generation);
    } finally {
      if (generation == _generation) _starting = false;
    }
  }

  bool _cancelled(int generation) => _disposed || generation != _generation;

  Future<void> _fail(int generation) async {
    if (_cancelled(generation)) return;
    await _release();
    _set(const SampleState(SamplePhase.failed));
  }

  void _onStatus(int generation, BackendStatus s) {
    if (generation != _generation || _starting) return;
    final current = state.value;
    if (s.phase == BackendPhase.failed) {
      unawaited(_fail(generation));
    } else if (s.phase == BackendPhase.completed) {
      unawaited(stop());
    } else if (current.active) {
      _set(
        SampleState(
          s.playing ? SamplePhase.playing : SamplePhase.paused,
          position: current.position,
          duration: current.duration,
        ),
      );
    }
  }

  /// Pauses the sample (it stays loaded).
  Future<void> pause() async {
    final b = _backend;
    if (b == null || state.value.phase != SamplePhase.playing) return;
    await b.pause();
    _set(
      SampleState(
        SamplePhase.paused,
        position: state.value.position,
        duration: state.value.duration,
      ),
    );
  }

  /// Resumes a paused sample.
  Future<void> resume() async {
    final b = _backend;
    if (b == null || state.value.phase != SamplePhase.paused) return;
    await _gate.pauseBook();
    await b.play();
    _set(
      SampleState(
        SamplePhase.playing,
        position: state.value.position,
        duration: state.value.duration,
      ),
    );
  }

  /// Stops and releases the sample; the book stays as it is (paused).
  Future<void> stop() async {
    _generation++;
    _starting = false;
    await _release();
    _set(SampleState.idle);
  }

  /// The app left the foreground: the sample ends.
  Future<void> appHidden() => stop();

  Future<void> _release() async {
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    _subs.clear();
    final download = _download;
    _download = null;
    if (download != null && !download.isCompleted) download.complete();
    final file = _file;
    _file = null;
    final b = _backend;
    _backend = null;
    if (b != null) {
      try {
        await b.dispose();
      } on Object {
        // Releasing a player that is already gone is not an error here.
      }
    }
    if (file != null) unawaited(SampleFetcher.discard(file));
  }

  /// Leaving the screen: stops the sample and detaches from the book.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _generation++;
    unawaited(_bookSub?.cancel());
    unawaited(_release());
    state.dispose();
  }
}

/// Makes the second backend of one preview (overridden in tests with a fake).
final sampleBackendFactoryProvider = Provider<AudioBackend Function()>((ref) {
  final session = ref.watch(audioSessionPortProvider);
  return () => JustAudioBackend(
    supportsBoost: false,
    configureSession: session is AudioSessionAdapter
        ? session.prepare
        : configureSpokenAudioSession,
  );
});

/// Writes the entry of a sample the device's player opened by itself into the
/// plugin's activity log. A downloaded sample has its entry from the host.
final streamedSampleLogProvider =
    Provider<void Function(String pluginId, Uri url, {required bool played})>((
      ref,
    ) {
      final handle = ref.watch(pluginHostProvider).value;
      return handle is PluginHostReady
          ? handle.host.logStreamedSample
          : (_, _, {required played}) {};
    });

/// How previews reach the book player (overridable).
final sampleBookGateProvider = FutureProvider<SampleBookGate>((ref) async {
  return EngineBookGate(await ref.watch(playbackEngineProvider.future));
});
