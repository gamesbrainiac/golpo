/// The device's connectivity for the whole app (task 3.38 of
/// add-search-and-downloads): ONE object serves the download policy, Search
/// and the acquisition flow.
///
/// Honest limits, from what `connectivity_plus` can report:
/// * it reports the TRANSPORT in use, not whether the internet is reachable:
///   a captive portal or a Wi-Fi network without uplink counts as online;
///   transfers then fail and retry through their normal path;
/// * it cannot tell whether a Wi-Fi network is itself metered: a phone
///   hotspot counts as Wi-Fi.
/// A transport it cannot classify (VPN alone, Bluetooth, other, an empty
/// list, a plugin error) is online with the kind UNKNOWN, which the download
/// policy treats as metered (owner decision of 2026-12-22).
library;

import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:golpo_core/golpo_core.dart';

/// How long a new network state must hold before it is published, so a
/// Wi-Fi handover (Wi-Fi, none, Wi-Fi) does not flap the downloads.
const Duration connectivityDebounce = Duration(milliseconds: 800);

/// Where the raw transports come from: the package in production, a fake in
/// tests.
abstract interface class ConnectivitySource {
  /// The transports in use now.
  Future<List<ConnectivityResult>> current();

  /// The transports each time they change.
  Stream<List<ConnectivityResult>> get changes;
}

/// The production source, over the `connectivity_plus` singleton.
final class PluginConnectivitySource implements ConnectivitySource {
  const PluginConnectivitySource();

  @override
  Future<List<ConnectivityResult>> current() =>
      Connectivity().checkConnectivity();

  @override
  Stream<List<ConnectivityResult>> get changes =>
      Connectivity().onConnectivityChanged;
}

/// Maps the transports in use to the core's network kind: Wi-Fi or Ethernet
/// wins over mobile (least restrictive real transport); only `none` is
/// offline; anything else, or nothing, is unknown (`metered`).
NetworkKind networkKindOf(List<ConnectivityResult> results) {
  if (results.contains(ConnectivityResult.wifi)) return NetworkKind.wifi;
  if (results.contains(ConnectivityResult.ethernet)) {
    return NetworkKind.ethernet;
  }
  if (results.contains(ConnectivityResult.mobile)) return NetworkKind.cellular;
  if (results.isNotEmpty &&
      results.every((r) => r == ConnectivityResult.none)) {
    return NetworkKind.offline;
  }
  return NetworkKind.metered;
}

/// What every consumer in the app reads: downloads ([NetworkConnectivity]),
/// Search ([SearchConnectivity], which it extends) and acquisition
/// ([ConnectivityPort]). Tests provide a fake of it.
abstract interface class AppConnectivity
    implements NetworkConnectivity, ConnectivityPort {}

/// [AppConnectivity] over a [ConnectivitySource].
///
/// Until [start] has read the first value it says online, kind unknown. Both
/// streams are broadcast, emit only changes (after a [debounce] on [clock])
/// and replay the latest value to each new listener. Nothing here throws.
final class PlatformConnectivity implements AppConnectivity {
  PlatformConnectivity({
    required this._source,
    required this._clock,
    this.debounce = connectivityDebounce,
  });

  final ConnectivitySource _source;
  final Clock _clock;
  final Duration debounce;

  NetworkKind _kind = NetworkKind.metered;
  NetworkKind? _pending;
  Timer? _timer;
  StreamSubscription<List<ConnectivityResult>>? _sub;
  bool _disposed = false;
  final _kinds = StreamController<NetworkKind>.broadcast(sync: true);

  /// Reads the first value (published at once) and starts listening.
  Future<void> start() async {
    if (_disposed || _sub != null) return;
    _sub = _source.changes.listen(
      (results) => _onRaw(networkKindOf(results)),
      onError: (Object _) => _onRaw(NetworkKind.metered),
    );
    NetworkKind first;
    try {
      first = networkKindOf(await _source.current());
    } on Object {
      first = NetworkKind.metered;
    }
    // A change that arrived while the read was out is newer: keep it.
    if (_disposed || _pending != null || _timer != null) return;
    _publish(first);
  }

  @override
  NetworkKind get kind => _kind;

  @override
  bool get isOnline => _kind != NetworkKind.offline;

  @override
  Stream<NetworkKind> get kindChanges => Stream<NetworkKind>.multi((c) {
    if (_disposed) {
      unawaited(c.close());
      return;
    }
    c.add(_kind);
    final sub = _kinds.stream.listen(c.add, onDone: () => unawaited(c.close()));
    c.onCancel = sub.cancel;
  });

  @override
  Stream<bool> get changes =>
      kindChanges.map((k) => k != NetworkKind.offline).distinct();

  void _onRaw(NetworkKind next) {
    if (_disposed) return;
    _timer?.cancel();
    _timer = null;
    if (next == _kind) {
      _pending = null;
      return;
    }
    _pending = next;
    _timer = _clock.schedule(debounce, () {
      _timer = null;
      final settled = _pending;
      _pending = null;
      if (settled != null) _publish(settled);
    });
  }

  void _publish(NetworkKind next) {
    if (_disposed || next == _kind) return;
    _kind = next;
    _kinds.add(next);
  }

  /// Stops listening; the streams end.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _timer?.cancel();
    await _sub?.cancel();
    await _kinds.close();
  }
}
