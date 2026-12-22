import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:golpo/platform/connectivity/platform_connectivity.dart';

/// A [ConnectivitySource] a test drives: [set] changes the transports and
/// emits them; [failNext] makes the next read throw.
final class FakeConnectivitySource implements ConnectivitySource {
  FakeConnectivitySource([this.results = const [ConnectivityResult.wifi]]);

  List<ConnectivityResult> results;
  Object? failCurrentWith;
  final _changes = StreamController<List<ConnectivityResult>>.broadcast(
    sync: true,
  );

  /// How many listeners the change stream has right now.
  bool get hasListener => _changes.hasListener;

  /// Sets and emits the transports in use.
  void set(List<ConnectivityResult> next) {
    results = next;
    _changes.add(next);
  }

  /// Emits an error on the change stream.
  void emitError(Object error) => _changes.addError(error);

  @override
  Future<List<ConnectivityResult>> current() async {
    final failure = failCurrentWith;
    if (failure != null) throw failure;
    return results;
  }

  @override
  Stream<List<ConnectivityResult>> get changes => _changes.stream;
}
