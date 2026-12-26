// The proof that the journey "plugin-isolation" can fail: the arrangement the
// app must never have. An endless loop runs in the real plugin sandbox, but on
// the UI isolate, and the player is one that is fed from the UI isolate. The
// journey's own meter must report the frozen screen and the gap in the sound.
//
// Only lower bounds are asserted: a busy machine makes a gap longer, never
// shorter.
@Timeout(Duration(seconds: 60))
library;

import 'dart:async';
import 'dart:isolate';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_plugin_host/testing.dart' show QuickJsSandbox;
import 'package:integration_test/integration_test.dart';

import '../../integration_test/support/audio_probe.dart';
import '../../integration_test/support/smoothness.dart';
import '../../integration_test/support/smoothness_meter.dart';

const _loopTime = Duration(milliseconds: 1500);

/// A plugin's endless loop, stopped by its CPU budget, on whichever isolate
/// calls this.
void _runaway() {
  final sandbox = QuickJsSandbox.create(cpuBudget: _loopTime);
  sandbox.eval('while (true) {}');
  sandbox.free();
}

/// An output with a tenth of a second of sound in it, refilled by a timer on
/// this isolate.
final class _FedFromTheUiIsolate implements AudioProbe {
  _FedFromTheUiIsolate() {
    _timer = Timer.periodic(const Duration(milliseconds: 10), (_) {
      _play();
      _buffered = const Duration(milliseconds: 100);
    });
  }

  late final Timer _timer;
  final _clock = Stopwatch()..start();
  var _last = Duration.zero;
  var _buffered = const Duration(milliseconds: 100);
  var _position = Duration.zero;
  var _underruns = 0;

  void _play() {
    final now = _clock.elapsed;
    var played = now - _last;
    if (played > _buffered) {
      played = _buffered;
      _underruns++;
    }
    _position += played;
    _buffered -= played;
    _last = now;
  }

  void stop() => _timer.cancel();

  @override
  bool get seesGaps => true;

  @override
  Future<void> attach() async {}

  @override
  Future<AudioSample> sample() async {
    _play();
    return AudioSample(
      clock: _last,
      position: _position,
      underruns: _underruns,
    );
  }

  @override
  Future<void> stall(Duration time) => throw UnsupportedError('not needed');
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a plugin on the UI isolate is caught', (tester) async {
    binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ListView.builder(
          itemCount: 1000,
          itemBuilder: (_, i) => Text('row $i'),
        ),
      ),
    );
    final player = _FedFromTheUiIsolate();
    addTearDown(player.stop);
    final meter = SmoothnessMeter(
      tester,
      scrolling: find.byType(ListView),
      probe: player,
    )..start();
    Future<Smoothness> measure(String name, FutureOr<void> Function() work) =>
        meter.during(name, () async {
          await pause(const Duration(milliseconds: 500));
          await work();
        });

    final control = await measure('control', () {});
    await measure('in a worker', () => Isolate.run(_runaway));
    final bad = await measure('on the UI', _runaway);
    await meter.stop();

    expect(bad.longestInterval, greaterThanOrEqualTo(_loopTime));
    expect(bad.audioLoss, greaterThan(const Duration(seconds: 1)));
    expect(bad.underruns, greaterThan(0));
    final problems = bad.problemsAgainst(control);
    expect(problems, contains(startsWith('audio gap: the position fell')));
    expect(problems, contains(startsWith('frozen screen')));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
