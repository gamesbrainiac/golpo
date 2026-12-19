/// The phone shake as a port, so the sleep timer never touches a sensor.
library;

import 'dart:async';

/// A stream of shake events. The real accelerometer adapter lives in the
/// app (`app/lib/platform/shake/`, the app wiring task 4.7); the timer only
/// listens.
///
/// On iOS the app is suspended in the background, so no shake arrives then;
/// that case is a source that delivers nothing, not a timer rule.
abstract interface class ShakeSource {
  /// One event per detected shake.
  Stream<void> get shakes;
}

/// A [ShakeSource] driven by hand: [shake] delivers one event. Used by tests
/// and as a stand-in until the sensor adapter exists.
final class ManualShakeSource implements ShakeSource {
  final _controller = StreamController<void>.broadcast(sync: true);

  @override
  Stream<void> get shakes => _controller.stream;

  /// Delivers one shake.
  void shake() => _controller.add(null);

  /// Closes the stream.
  Future<void> dispose() => _controller.close();
}
