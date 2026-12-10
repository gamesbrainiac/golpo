/// A scripted [OutputRouteSource].
library;

import 'dart:async';

import '../output/output_route.dart';

/// A route source for tests: [route] changes are published to [changes].
final class FakeOutputRouteSource implements OutputRouteSource {
  /// Creates a source whose route starts as [initial].
  FakeOutputRouteSource([OutputRoute initial = OutputRoute.phoneSpeaker])
    : _route = initial;

  OutputRoute _route;
  final _changes = StreamController<OutputRoute>.broadcast();

  /// How many times [current] was asked.
  int reads = 0;

  /// The route now; setting it to another route publishes the change.
  OutputRoute get route => _route;
  set route(OutputRoute value) {
    if (value == _route) return;
    _route = value;
    _changes.add(value);
  }

  @override
  Future<OutputRoute> current() async {
    reads++;
    return _route;
  }

  @override
  Stream<OutputRoute> get changes => _changes.stream;

  /// Closes [changes].
  Future<void> dispose() => _changes.close();
}
