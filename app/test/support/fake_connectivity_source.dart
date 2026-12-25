import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:golpo/platform/connectivity/connectivity_providers.dart';
import 'package:golpo/platform/connectivity/platform_connectivity.dart';
import 'package:golpo_core/playback/testing.dart';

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

/// The default of every app-level widget test: the app's real connectivity
/// over a source that sits on Wi-Fi and never changes, so no test reaches the
/// package's platform channel.
Override quietConnectivityOverride() =>
    platformConnectivityProvider.overrideWith(
      (ref) => PlatformConnectivity(
        source: FakeConnectivitySource(),
        clock: FakeClock(),
      )..start(),
    );

/// The device in airplane mode: the app's real connectivity over a source
/// that reports no transport and never changes.
Override offlineConnectivityOverride() =>
    platformConnectivityProvider.overrideWith(
      (ref) => PlatformConnectivity(
        source: FakeConnectivitySource(const [ConnectivityResult.none]),
        clock: FakeClock(),
      )..start(),
    );
