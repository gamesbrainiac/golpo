import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:golpo/platform/cast/cast_receiver_config.dart';
import 'package:golpo_core/golpo_core.dart';

/// [CastClient] over the platform channel `me.nafiulis.golpo/cast`.
///
/// Dart to native: `startDiscovery` (`appId`; answers `scanning` or
/// `unavailable`), `stopDiscovery`. Native to Dart: `devices` (a list of
/// `{id, name}` maps, the receivers found now, sent on every change while
/// discovery runs). A platform without the channel (iOS, which has no Cast, and the
/// host) or a failure answers `unavailable`, never an error. The session calls
/// ([connect] and the rest) are sent as channel calls too, but the platform
/// does not implement them yet: it replies "not implemented" and they throw
/// [UnsupportedError], [connection] stays disconnected and [status] is silent.
/// The rules for that side are the contract of [RemoteTransport].
final class ChannelCastClient implements CastClient {
  /// Creates the client; [channel] is the test seam.
  ChannelCastClient([MethodChannel? channel])
    : _channel = channel ?? const MethodChannel(channelName) {
    _channel.setMethodCallHandler(_onNative);
  }

  /// The platform channel's name.
  static const channelName = 'me.nafiulis.golpo/cast';

  final MethodChannel _channel;
  final _devicesChanges = StreamController<List<RemoteDevice>>.broadcast();
  final _discoveryChanges = StreamController<CastDiscoveryState>.broadcast();
  final _statuses = StreamController<RemoteStatus>.broadcast();
  var _devices = const <RemoteDevice>[];
  var _state = CastDiscoveryState.idle;
  RemoteDevice? _connected;

  @override
  CastDiscoveryState get discoveryState => _state;

  @override
  Stream<CastDiscoveryState> get discoveryStateChanges =>
      _discoveryChanges.stream;

  @override
  List<RemoteDevice> get devices => _devices;

  @override
  Stream<List<RemoteDevice>> get devicesChanges => _devicesChanges.stream;

  @override
  RemoteDevice? get connected => _connected;

  @override
  RemoteConnection get connection => RemoteConnection.disconnected;

  @override
  Stream<RemoteConnection> get connectionChanges => const Stream.empty();

  @override
  Stream<RemoteStatus> get status => _statuses.stream;

  @override
  Future<RemoteStatus?> requestStatus() async {
    await _session('requestStatus');
    return null;
  }

  @override
  Future<void> startDiscovery() async {
    if (_state == CastDiscoveryState.scanning) return;
    // Unavailable (no Google Play services, or no channel) does not change
    // while the app runs: the picker opening again must not ask again.
    if (_state == CastDiscoveryState.unavailable) return;
    try {
      final answer = await _channel.invokeMethod<String>('startDiscovery', {
        'appId': CastReceiverConfig.appId,
      });
      _setState(
        answer == 'scanning'
            ? CastDiscoveryState.scanning
            : CastDiscoveryState.unavailable,
      );
    } on Object catch (error) {
      // MissingPluginException (no channel on this platform) or a platform
      // failure: Cast is simply not offered.
      debugPrint('Cast discovery unavailable: $error');
      _setState(CastDiscoveryState.unavailable);
    }
  }

  @override
  Future<void> stopDiscovery() async {
    if (_state != CastDiscoveryState.scanning) return;
    _setState(CastDiscoveryState.idle);
    _setDevices(const []);
    try {
      await _channel.invokeMethod<void>('stopDiscovery');
    } on Object catch (error) {
      debugPrint('Cast discovery not stopped: $error');
    }
  }

  Future<Object?> _onNative(MethodCall call) async {
    if (call.method != 'devices') return null;
    // A late list after stopDiscovery must not bring rows back.
    if (_state != CastDiscoveryState.scanning) return null;
    final raw = call.arguments;
    if (raw is! List) return null;
    final found = <RemoteDevice>[];
    for (final entry in raw) {
      if (entry is! Map) continue;
      final id = entry['id'];
      final name = entry['name'];
      if (id is String && id.isNotEmpty) {
        found.add(RemoteDevice(id: id, name: name is String ? name : ''));
      }
    }
    _setDevices(found);
    return null;
  }

  void _setState(CastDiscoveryState next) {
    if (_state == next) return;
    _state = next;
    if (!_discoveryChanges.isClosed) _discoveryChanges.add(next);
  }

  void _setDevices(List<RemoteDevice> next) {
    if (listEquals(_devices, next)) return;
    _devices = List.unmodifiable(next);
    if (!_devicesChanges.isClosed) _devicesChanges.add(_devices);
  }

  Future<void> _session(String method, [Object? arguments]) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } on MissingPluginException {
      throw UnsupportedError('Cast $method is not available on this platform');
    }
  }

  /// Stops listening to the platform and closes the streams.
  Future<void> dispose() async {
    _channel.setMethodCallHandler(null);
    await _devicesChanges.close();
    await _discoveryChanges.close();
    await _statuses.close();
  }

  @override
  Future<void> connect(String id) => _session('connect', {'id': id});

  @override
  Future<void> load(Uri url, Duration position) => _session('load', {
    'url': url.toString(),
    'positionMs': position.inMilliseconds,
  });

  @override
  Future<void> play() => _session('play');

  @override
  Future<void> pause() => _session('pause');

  @override
  Future<void> seek(Duration position) =>
      _session('seek', {'positionMs': position.inMilliseconds});

  @override
  Future<void> setRate(double rate) => _session('setRate', {'rate': rate});

  @override
  Future<void> setVolume(double volume) =>
      _session('setVolume', {'volume': volume});

  @override
  Future<void> disconnect({bool stopReceiver = true}) async {
    _connected = null;
    await _session('disconnect', {'stopReceiver': stopReceiver});
  }
}
