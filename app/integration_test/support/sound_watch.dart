// Was the sound interrupted while something else happened? Measured, for the
// journeys in which a book plays on through a fault.
//
// Three things are looked at from [SoundWatch.start] to [SoundWatch.stop]:
//  - the player's position against a monotonic clock, about ten times a second.
//    At speed 1 both move equally. What the sound loses in a pause or a gap it
//    never catches up, and a jump shows as well ([SoundReport.drift]);
//  - what the player was told: a pause, seek or new load that ended between two
//    samples is still in the list ([DownloadJourney.playerCalls]);
//  - every state of the app's engine, for anything that is not "playing".
//
// How much that proves depends on the player:
//  - Android: the player's own position as its playback thread reported it, and
//    its count of empty outputs (`E2eAudioProbe.kt`): a gap is seen;
//  - iOS: just_audio computes the position between two events from the clock, so
//    a gap is seen only when the player says that it waits;
//  - the host: a pretend player that cannot stutter. It shows that nothing in
//    the app stopped, moved or reloaded the sound, and no more.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo_core/golpo_core.dart';

import '../e2e/environment.dart';
import 'audio_probe.dart';
import 'download_journey.dart';
import 'smoothness.dart' show AudioSample, audioLossAllowance;

/// What was seen of the sound over one stretch of time.
final class SoundReport {
  /// Throws [StateError] when there is too little to judge: nothing measured
  /// must never read as nothing wrong.
  SoundReport(
    List<AudioSample> samples, {
    this.calls = const [],
    this.states = const [],
  }) : length = samples.isEmpty
           ? Duration.zero
           : samples.last.clock - samples.first.clock,
       underruns = samples.isEmpty
           ? 0
           : samples.last.underruns - samples.first.underruns,
       silent = samples.where((s) => !s.playing).length,
       drift = _drift(samples) {
    if (samples.length < 5 || length < const Duration(seconds: 1)) {
      throw StateError('${samples.length} samples in $length: too few');
    }
  }

  /// How long was measured.
  final Duration length;

  /// How far position and clock came apart, either way.
  final Duration drift;

  /// How often the output ran empty (known on Android only).
  final int underruns;

  /// In how many samples the player was not playing.
  final int silent;

  /// What the player was told meanwhile.
  final List<String> calls;

  /// The states of the app's engine meanwhile that are not "playing".
  final List<String> states;

  /// Everything that is an interruption; empty when the sound went on.
  List<String> get problems => [
    if (drift > audioLossAllowance)
      'position and clock came ${drift.inMilliseconds} ms apart',
    if (underruns > 0) 'the output ran empty $underruns times',
    if (silent > 0) 'not playing in $silent samples',
    if (calls.isNotEmpty) 'the player was told: ${calls.join(', ')}',
    if (states.isNotEmpty) 'the app was ${states.join(', ')}',
  ];

  static Duration _drift(List<AudioSample> samples) {
    if (samples.isEmpty) return Duration.zero;
    final lags = [for (final s in samples) s.clock - s.position]..sort();
    return lags.last - lags.first;
  }
}

/// The position of [_audio] where there is no native probe.
final class _BackendProbe implements AudioProbe {
  _BackendProbe(this._audio);

  final AudioBackend _audio;
  final _clock = Stopwatch()..start();

  @override
  bool get seesGaps => false;

  @override
  Future<void> attach() async {}

  @override
  Future<AudioSample> sample() async => AudioSample(
    clock: _clock.elapsed,
    position: _audio.position,
    playing: _audio.status.isSounding,
  );

  @override
  Future<void> stall(Duration time) => throw UnsupportedError('no probe');
}

/// Watches the sound of a running app. The book must be ONE file: the
/// position is the player's, which starts again with each file.
final class SoundWatch {
  SoundWatch._(this._app, this.probe);

  /// Starts to measure; the book must be playing.
  static Future<SoundWatch> start(DownloadJourney app) async {
    final watch = SoundWatch._(
      app,
      onTestCopy && Platform.isAndroid
          ? NativeAudioProbe()
          : _BackendProbe(app.audio),
    );
    await watch.probe.attach();
    watch._begin();
    return watch;
  }

  final DownloadJourney _app;
  final AudioProbe probe;
  final _samples = <AudioSample>[];
  final _states = <String>[];
  late final int _callsBefore;
  late final StreamSubscription<PlaybackState> _engine;
  late final Future<void> _sampler;
  var _on = true;

  void _begin() {
    _callsBefore = _app.playerCalls.length;
    _engine = _app.container
        .read(playbackEngineProvider)
        .requireValue
        .states
        .listen((s) {
          if (s.status != PlaybackStatus.playing) _states.add(s.status.name);
          if (s.error != null) _states.add('in error');
        });
    _sampler = () async {
      while (_on) {
        _samples.add(await probe.sample());
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      _samples.add(await probe.sample());
    }();
    // A failure is reported by [stop], not as an uncaught error before it.
    _sampler.ignore();
  }

  /// Ends the measuring.
  Future<SoundReport> stop() async {
    _on = false;
    await _app.tester.runAsync(() => _sampler);
    await _engine.cancel();
    return SoundReport(
      _samples,
      calls: _app.playerCalls.sublist(_callsBefore),
      states: _states,
    );
  }

  /// Ends the measuring and fails when the sound was interrupted. Answers how
  /// long it was measured, for the journey's line.
  Future<Duration> wentOn(String while_) async {
    final report = await stop();
    expect(report.problems, isEmpty, reason: 'the sound while $while_');
    return report.length;
  }
}
