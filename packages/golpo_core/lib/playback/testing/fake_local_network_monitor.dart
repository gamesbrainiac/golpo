/// A scripted [LocalNetworkMonitor].
library;

import 'dart:async';

import '../output/local_network_monitor.dart';

/// A network monitor for tests: setting [wifiAddress] publishes the change.
final class FakeLocalNetworkMonitor implements LocalNetworkMonitor {
  /// Creates a monitor that reports [wifiAddress] (loopback by default, so
  /// tests bind to loopback only).
  FakeLocalNetworkMonitor([String? wifiAddress = '127.0.0.1'])
    : _address = wifiAddress;

  String? _address;
  final _changes = StreamController<String?>.broadcast(sync: true);

  @override
  String? get wifiAddress => _address;

  /// Changes the address (null: Wi-Fi lost) and publishes it.
  set wifiAddress(String? value) {
    _address = value;
    _changes.add(value);
  }

  @override
  Stream<String?> get wifiAddressChanges => _changes.stream;

  /// Closes the change stream.
  Future<void> dispose() => _changes.close();
}
