// Takes the samples of `smoothness.dart` from a running app.
library;

import 'dart:ui' show FramePhase;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import 'audio_probe.dart';
import 'smoothness.dart';

/// Real time (the journeys measured here run in the live test binding).
Future<void> pause(Duration time) => Future<void>.delayed(time);

/// Measures the running app, with the list in motion, while something happens.
final class SmoothnessMeter {
  /// [scrolling] is the list to keep in motion, or an ancestor of it. With
  /// [engine], every moment it is not playing is noted in [stops].
  SmoothnessMeter(
    this.tester, {
    required this.scrolling,
    required this.probe,
    this.engine,
  });

  final WidgetTester tester;
  final AudioProbe probe;
  final PlaybackEngine? engine;
  final Finder scrolling;

  final _timings = <FrameTiming>[];

  /// Every measurement during which playback stopped, with the state it was in.
  final stops = <String>[];
  var _scrolling = true;
  late final Future<void> _scroll;

  /// The time between two frames of this display, from the first measurement.
  Duration? _period;

  void start() {
    SchedulerBinding.instance.addTimingsCallback(_timings.addAll);
    _scroll = _scrollForEver();
  }

  Future<void> stop() async {
    _scrolling = false;
    await _scroll;
    SchedulerBinding.instance.removeTimingsCallback(_timings.addAll);
  }

  Future<void> _scrollForEver() async {
    final position = tester
        .state<ScrollableState>(
          find.descendant(of: scrolling, matching: find.byType(Scrollable)),
        )
        .position;
    for (var down = true; _scrolling; down = !down) {
      await position.animateTo(
        down ? 2000 : 0,
        duration: const Duration(seconds: 3),
        curve: Curves.linear,
      );
    }
  }

  /// Runs [work], for at least [atLeast], and measures meanwhile.
  /// [mayStop]: playback is disturbed on purpose.
  Future<Smoothness> during(
    String name,
    Future<void> Function() work, {
    Duration atLeast = const Duration(seconds: 4),
    bool mayStop = false,
  }) async {
    final audio = [await probe.sample()];
    var pausedBy = '';
    final states = engine?.states.listen((s) {
      if (s.status != PlaybackStatus.playing) pausedBy = s.status.name;
    });
    var sampling = true;
    final sampler = () async {
      while (sampling) {
        await pause(const Duration(milliseconds: 100));
        audio.add(await probe.sample());
      }
    }();
    int frameNow() => tester.binding.platformDispatcher.frameData.frameNumber;
    final first = frameNow();
    _timings.removeWhere((t) => t.frameNumber < first);
    try {
      await Future.wait([work(), pause(atLeast)]);
    } finally {
      sampling = false;
      await sampler;
      await states?.cancel();
    }
    // One frame more: a freeze at the very end shows in that one. The engine
    // hands frame timings over in batches, up to a second late.
    final last = frameNow() + 1;
    final late = Stopwatch()..start();
    while (_timings.isEmpty || _timings.last.frameNumber < last) {
      if (late.elapsed > const Duration(seconds: 10)) {
        fail('$name: the engine reported no frame $last');
      }
      await pause(const Duration(milliseconds: 50));
    }
    final frames = [
      for (final t in _timings)
        if (t.frameNumber >= first && t.frameNumber <= last)
          FrameSample(
            finished: Duration(
              microseconds: t.timestampInMicroseconds(FramePhase.rasterFinish),
            ),
            build: t.buildDuration,
            raster: t.rasterDuration,
          ),
    ];
    if (pausedBy.isNotEmpty && !mayStop) {
      stops.add('$name: playback stopped ($pausedBy)');
    }
    final result = Smoothness.of(
      audio,
      frames,
      period: _period ??= usualInterval(frames),
    );
    // The runner keeps what is printed.
    debugPrint('ISOLATION ${name.padRight(16)} $result');
    return result;
  }
}
