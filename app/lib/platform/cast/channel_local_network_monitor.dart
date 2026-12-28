import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:golpo_core/golpo_core.dart';

/// [LocalNetworkMonitor] over the platform channel
/// `me.nafiulis.golpo/local_network` (Android only: only Cast needs it).
///
/// It asks nothing before [start]; until then, and without the channel, the
/// phone counts as not on Wi-Fi. The address is never logged.
final class ChannelLocalNetworkMonitor implements LocalNetworkMonitor {
  /// Creates the monitor; [channel] is the test seam.
  ChannelLocalNetworkMonitor([MethodChannel? channel])
    : _channel = channel ?? const MethodChannel(channelName);

  /// The platform channel's name.
  static const channelName = 'me.nafiulis.golpo/local_network';

  final MethodChannel _channel;
  final _changes = StreamController<String?>.broadcast(sync: true);
  String? _address;
  Future<void>? _started;
  bool _watching = false;

  @override
  String? get wifiAddress => _address;

  @override
  Stream<String?> get wifiAddressChanges => _changes.stream;

  /// Starts watching, once, and completes when the address now is known.
  /// Never throws.
  Future<void> start() => _started ??= _start();

  Future<void> _start() async {
    try {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'address') _set(call.arguments);
      });
      _watching = true;
      _set(await _channel.invokeMethod<Object>('watch'));
    } on Object catch (error) {
      debugPrint('Wi-Fi address not available: ${error.runtimeType}');
    }
  }

  void _set(Object? raw) {
    final next = raw is String && raw.isNotEmpty ? raw : null;
    if (next == _address || _changes.isClosed) return;
    _address = next;
    _changes.add(next);
  }

  /// Stops listening to the platform.
  Future<void> dispose() async {
    if (_watching) _channel.setMethodCallHandler(null);
    await _changes.close();
  }
}
