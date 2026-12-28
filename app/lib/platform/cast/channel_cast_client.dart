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
/// host) or a failure answers `unavailable`, never an error.
///
/// The session calls ([connect] and the rest) are channel calls of the same
/// name; `CastSessionController` on the Android side keeps the contract of
/// [RemoteTransport] and answers each within its limit. One that fails throws
/// a [CastCallException], which carries a fixed word and nothing of the
/// address, the title or the receiver; without a channel it throws
/// [UnsupportedError]. During a session native sends `connection` and
/// `status`, each with the number [connect] gave the session: what comes late
/// from an earlier session, twice or malformed is dropped.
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
  final _connections = StreamController<RemoteConnection>.broadcast();

  /// What native found while scanning.
  var _found = const <RemoteDevice>[];
  var _devices = const <RemoteDevice>[];
  var _state = CastDiscoveryState.idle;
  var _connection = RemoteConnection.disconnected;

  /// The number of the session. It starts at the clock, so a client made after
  /// a hot restart does not take an old session's events for its own.
  int _session = DateTime.now().microsecondsSinceEpoch;

  /// The receiver of session [_session], or null when that session is over.
  RemoteDevice? _receiver;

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
  RemoteDevice? get connected =>
      _connection == RemoteConnection.disconnected ? null : _receiver;

  @override
  RemoteConnection get connection => _connection;

  @override
  Stream<RemoteConnection> get connectionChanges => _connections.stream;

  @override
  Stream<RemoteStatus> get status => _statuses.stream;

  @override
  Future<RemoteStatus?> requestStatus() async {
    final answer = await _call<Object>('requestStatus');
    if (answer == null) return null;
    return _statusOf(answer) ??
        (throw const CastCallException('requestStatus', 'malformed'));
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
      debugPrint('Cast discovery unavailable: ${error.runtimeType}');
      _setState(CastDiscoveryState.unavailable);
    }
  }

  @override
  Future<void> stopDiscovery() async {
    if (_state != CastDiscoveryState.scanning) return;
    _setState(CastDiscoveryState.idle);
    _found = const [];
    _updateDevices();
    try {
      await _channel.invokeMethod<void>('stopDiscovery');
    } on Object catch (error) {
      debugPrint('Cast discovery not stopped: ${error.runtimeType}');
    }
  }

  Future<Object?> _onNative(MethodCall call) async {
    switch (call.method) {
      case 'devices':
        _onDevices(call.arguments);
      case 'connection':
        _onConnection(call.arguments);
      case 'status':
        _onStatus(call.arguments);
    }
    return null;
  }

  void _onDevices(Object? raw) {
    // A late list after stopDiscovery must not bring rows back.
    if (_state != CastDiscoveryState.scanning) return;
    if (raw is! List) return;
    final found = <RemoteDevice>[];
    for (final entry in raw) {
      if (entry is! Map) continue;
      final id = entry['id'];
      final name = entry['name'];
      if (id is String && id.isNotEmpty) {
        found.add(RemoteDevice(id: id, name: name is String ? name : ''));
      }
    }
    _found = found;
    _updateDevices();
  }

  void _onConnection(Object? raw) {
    if (raw is! Map || raw['session'] != _session || _receiver == null) return;
    switch (raw['state']) {
      case 'connected':
        _setConnection(RemoteConnection.connected);
      case 'reconnecting' when _connection == RemoteConnection.connected:
        _setConnection(RemoteConnection.reconnecting);
      case 'disconnected':
        _end();
    }
  }

  void _onStatus(Object? raw) {
    if (raw is! Map || raw['session'] != _session) return;
    if (_connection != RemoteConnection.connected) return;
    final status = _statusOf(raw['status']);
    if (status != null && !_statuses.isClosed) _statuses.add(status);
  }

  /// The status in [raw], or null when it is malformed.
  static RemoteStatus? _statusOf(Object? raw) {
    if (raw is! Map) return null;
    final position = raw['positionMs'];
    final playing = raw['playing'];
    final rate = raw['rate'];
    final volume = raw['volume'];
    final item = RemoteItemState.values.asNameMap()[raw['item']];
    final url = raw['url'];
    final duration = raw['durationMs'];
    if (position is! int || position < 0 || playing is! bool) return null;
    if (rate is! num || !rate.isFinite || rate <= 0) return null;
    if (volume is! num || !volume.isFinite || item == null) return null;
    return RemoteStatus(
      position: Duration(milliseconds: position),
      playing: playing,
      rate: rate.toDouble(),
      volume: volume.toDouble().clamp(0, 1),
      item: item,
      // An item whose name is no address is another app's, not an unknown one.
      url: url is String ? Uri.tryParse(url) ?? _foreign : null,
      duration: duration is int && duration > 0
          ? Duration(milliseconds: duration)
          : null,
    );
  }

  static final _foreign = Uri(scheme: 'cast', path: 'other');

  void _setConnection(RemoteConnection next) {
    if (_connection == next) return;
    _connection = next;
    _updateDevices(announce: next == RemoteConnection.disconnected);
    if (!_connections.isClosed) _connections.add(next);
  }

  /// Session [_session] is over; nothing more is heard of it.
  void _end() {
    _receiver = null;
    _setConnection(RemoteConnection.disconnected);
  }

  void _setState(CastDiscoveryState next) {
    if (_state == next) return;
    _state = next;
    if (!_discoveryChanges.isClosed) _discoveryChanges.add(next);
  }

  /// The found receivers, and the one of the session also when it is not
  /// among them (discovery stopped).
  void _updateDevices({bool announce = false}) {
    final session = connected;
    final next = [
      ..._found,
      if (session != null && !_found.any((d) => d.id == session.id)) session,
    ];
    if (listEquals(_devices, next) && !announce) return;
    _devices = List.unmodifiable(next);
    if (!_devicesChanges.isClosed) _devicesChanges.add(_devices);
  }

  @override
  Future<String?> receiverAddress(String id) async {
    try {
      return await _call<String>('receiverAddress', {'id': id});
    } on Object catch (error) {
      debugPrint('Cast receiver address not known: ${error.runtimeType}');
      return null;
    }
  }

  @override
  Future<CastLeftover> endLeftover() async {
    try {
      final answer = await _channel.invokeMethod<Object>('endLeftover', {
        'appId': CastReceiverConfig.appId,
      });
      return CastLeftover.values.asNameMap()[answer] ?? CastLeftover.none;
    } on MissingPluginException {
      return CastLeftover.none;
    } on Object catch (error) {
      debugPrint('Cast leftover not ended: ${error.runtimeType}');
      return CastLeftover.unconfirmed;
    }
  }

  Future<T?> _call<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      throw UnsupportedError('Cast $method is not available on this platform');
    } on PlatformException catch (error) {
      // Only the code: a message could hold an address or a name.
      throw CastCallException(method, error.code);
    }
  }

  /// Stops listening to the platform and closes the streams.
  Future<void> dispose() async {
    _channel.setMethodCallHandler(null);
    await _devicesChanges.close();
    await _discoveryChanges.close();
    await _statuses.close();
    await _connections.close();
  }

  @override
  Future<void> connect(String id, {bool takeOver = false}) async {
    final device = _devices.where((d) => d.id == id).firstOrNull;
    if (device == null) throw const CastCallException('connect', 'notFound');
    _end();
    final session = ++_session;
    _receiver = device;
    try {
      await _call<void>('connect', {
        'session': session,
        'id': id,
        if (takeOver) 'takeOver': true,
      });
    } on CastCallException catch (error) {
      if (session == _session) _end();
      // The receiver plays for another app (add-playback task 7.14).
      if (error.call == 'connect' && error.code == 'busy') {
        throw const RemoteReceiverBusy();
      }
      rethrow;
    } on Object {
      if (session == _session) _end();
      rethrow;
    }
    // It may have ended, or been replaced, before the answer was read.
    if (session != _session || _receiver == null) {
      throw const CastCallException('connect', 'ended');
    }
    if (_connection == RemoteConnection.disconnected) {
      _setConnection(RemoteConnection.connected);
    }
  }

  @override
  Future<void> load(Uri url, Duration position, {String? contentType}) =>
      _call<void>('load', {
        'url': url.toString(),
        'positionMs': position.inMilliseconds,
        'contentType': ?contentType,
      });

  @override
  Future<void> play() => _call<void>('play');

  @override
  Future<void> pause() => _call<void>('pause');

  @override
  Future<void> seek(Duration position) =>
      _call<void>('seek', {'positionMs': position.inMilliseconds});

  @override
  Future<void> setRate(double rate) => _call<void>('setRate', {'rate': rate});

  @override
  Future<void> setVolume(double volume) =>
      _call<void>('setVolume', {'volume': volume});

  @override
  Future<void> disconnect({bool stopReceiver = true}) async {
    final session = _session;
    try {
      await _call<void>('disconnect', {'stopReceiver': stopReceiver});
    } finally {
      // Also when it was not confirmed: native has let go of the session.
      if (session == _session) _end();
    }
  }
}

/// A Cast session call that failed. It names the [call] and a [code] of the
/// Android side's `CastFailure` (`notFound`, `timeout`, `failed`,
/// `notConnected`, `ended`, `superseded`, `badArguments`, `unavailable`, `busy`
/// on a connect that [RemoteReceiverBusy] reports) or
/// `malformed`, so it is safe to log.
final class CastCallException implements Exception {
  /// Creates the failure of [call].
  const CastCallException(this.call, this.code);

  /// The call, by its name on the channel.
  final String call;

  /// Why it failed.
  final String code;

  @override
  String toString() => 'CastCallException($call: $code)';
}
