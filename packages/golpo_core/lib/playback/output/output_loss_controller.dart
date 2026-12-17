/// Pauses the book when the output it plays on goes away (add-playback task
/// 7.7; spec "Automatic route changes").
library;

import 'dart:async';

import '../playback_engine.dart';
import 'output_coordinator.dart';

/// Turns the coordinator's [OutputCoordinator.lostOutputs] into a pause of
/// the [engine].
///
/// **Policy** (spec "Automatic route changes", "Switching outputs during
/// playback"):
///
/// | Change | What happens |
/// |---|---|
/// | A Bluetooth or wired device connects and the platform routes to it | nothing here: the platform moves the audio, the coordinator marks it current and the book keeps playing at its position and speed |
/// | The listener picks another output | nothing here: the move is not a loss, the port moves audio without pausing or seeking |
/// | The current wired, Bluetooth or car output disconnects | pause if playing; never resume, also not on reconnect |
/// | The current Cast session is lost | pause if playing; the picker shows the phone as current |
///
/// This controller never selects an output: when the current device goes,
/// the platform's fallback (the phone speaker) becomes current while the book
/// is paused, so nothing plays on it. On Android the platform's
/// becoming-noisy signal (handled by `AudioSessionController`) usually pauses
/// first; a second pause is a no-op. Each loss is handled in order, one at a
/// time.
final class OutputLossController {
  /// Creates the controller; nothing happens before [start].
  OutputLossController({required this.engine, required this.coordinator});

  /// The engine paused on a loss.
  final PlaybackEngine engine;

  /// Where the losses come from. Its owner starts and disposes it.
  final OutputCoordinator coordinator;

  StreamSubscription<OutputChoice>? _subscription;
  Future<void> _chain = Future.value();
  bool _disposed = false;

  /// Completes when every loss received so far was handled.
  Future<void> get idle => _chain;

  /// Starts listening. Idempotent.
  void start() {
    if (_subscription != null || _disposed) return;
    _subscription = coordinator.lostOutputs.listen(
      (_) => _chain = _chain.then((_) => _onLost()),
    );
  }

  Future<void> _onLost() async {
    if (_disposed || !engine.state.isPlaying) return;
    await engine.pause();
  }

  /// Stops listening. The engine and the coordinator are left to their
  /// owners.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _subscription?.cancel();
    await _chain;
  }
}
