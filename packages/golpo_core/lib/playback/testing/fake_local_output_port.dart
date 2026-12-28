/// A scripted [LocalOutputPort].
library;

import 'dart:async';

import '../output/output_coordinator.dart';

/// A local output port for tests: [outputs] changes are published to
/// [changes], and [switchTo] marks the chosen output current unless
/// [programmatic] is false (the older-Android case: the system switcher opens
/// instead).
final class FakeLocalOutputPort implements LocalOutputPort {
  /// Creates a port with the outputs [initial].
  FakeLocalOutputPort(List<LocalOutput> initial) : _outputs = initial;

  List<LocalOutput> _outputs;
  final _changes = StreamController<List<LocalOutput>>.broadcast();

  /// Whether the platform can route to a chosen device by itself.
  bool programmatic = true;

  /// Whether the platform refuses every switch.
  bool refuse = false;

  /// The ids passed to [switchTo], in order.
  final List<String> switches = [];

  /// The outputs now; setting them publishes the change.
  List<LocalOutput> get outputsNow => _outputs;
  set outputsNow(List<LocalOutput> value) {
    _outputs = value;
    _changes.add(value);
  }

  @override
  Future<List<LocalOutput>> outputs() async => _outputs;

  @override
  Stream<List<LocalOutput>> get changes => _changes.stream;

  @override
  Future<OutputSwitchOutcome> switchTo(String id) async {
    switches.add(id);
    if (refuse || !_outputs.any((o) => o.id == id)) {
      return OutputSwitchOutcome.failed;
    }
    if (!programmatic) return OutputSwitchOutcome.systemSwitcherOpened;
    outputsNow = [
      for (final o in _outputs)
        LocalOutput(id: o.id, route: o.route, isCurrent: o.id == id),
    ];
    return OutputSwitchOutcome.moved;
  }

  /// Closes [changes].
  Future<void> dispose() => _changes.close();
}
