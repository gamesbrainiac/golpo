/// A scripted Cast client for the `audio-output` scenarios (add-playback
/// task 7.1).
library;

import 'dart:async';

import '../output/cast_client.dart';
import '../output/remote_transport.dart';
import 'simulated_cast_receiver.dart';

/// One Cast speaker the fake finds (a [RemoteDevice]).
typedef FakeCastDevice = RemoteDevice;

/// What a receiver reports back while a session runs (a [RemoteStatus]).
typedef FakeCastStatus = RemoteStatus;

/// The Cast speakers on a simulated Wi-Fi network (add-playback task 7.8):
/// the simulated receiver side. A [FakeCastClient] built over it sees them
/// only while its discovery runs.
final class SimulatedCastNetwork {
  final _receivers = <RemoteDevice>[];
  final _listeners = <void Function()>[];

  /// The speakers online now.
  List<RemoteDevice> get receivers => List.unmodifiable(_receivers);

  /// A speaker comes online (the same id and name twice does nothing).
  void bringOnline(RemoteDevice device) {
    if (_receivers.contains(device)) return;
    _receivers.add(device);
    _notify();
  }

  /// A speaker goes offline.
  void takeOffline(String id) {
    final before = _receivers.length;
    _receivers.removeWhere((d) => d.id == id);
    if (_receivers.length != before) _notify();
  }

  void _notify() {
    for (final listener in List.of(_listeners)) {
      listener();
    }
  }
}

/// A [CastClient] for tests with every call scripted.
///
/// Without a [SimulatedCastNetwork] it keeps the scripted [addDevice] list
/// visible at all times (the picker tests of PLY-704). With one, [devices]
/// are the network's speakers while discovery scans and empty otherwise, as
/// on a phone. [simulateUnavailable] makes discovery report "unavailable"
/// like a phone without Google Play services.
///
/// Without a [receiver] the session calls are only recorded. With one they
/// act on it and its reports arrive on [status] (synchronously). [gate],
/// [refuse], [dropConnection], [restoreConnection] and [endSession] script
/// what goes wrong.
final class FakeCastClient implements CastClient {
  /// Creates a client, optionally looking at [network].
  FakeCastClient({SimulatedCastNetwork? network, this.receiver})
    : _network = network {
    network?._listeners.add(_networkChanged);
    receiver?.onStatus = (s) {
      if (connection == RemoteConnection.connected) report(s);
    };
  }

  /// The receiver behind every session, or null to only record the calls.
  final SimulatedCastReceiver? receiver;

  /// The calls that throw, by name (`load`).
  final Set<String> refuse = {};

  /// The receivers (by id) that play for another app: a connect throws
  /// [RemoteReceiverBusy] unless it asks to take over.
  final Set<String> busy = {};

  /// When set, every session call waits for it before it takes effect.
  Future<void> Function(String call)? gate;

  final SimulatedCastNetwork? _network;
  final _devices = <FakeCastDevice>[];
  final _deviceChanges = StreamController<List<FakeCastDevice>>.broadcast();
  final _statuses = StreamController<FakeCastStatus>.broadcast(sync: true);
  final _connections = StreamController<RemoteConnection>.broadcast(sync: true);
  var _connection = RemoteConnection.disconnected;
  final _discoveryChanges = StreamController<CastDiscoveryState>.broadcast();
  var _discovery = CastDiscoveryState.idle;
  var _unavailable = false;

  /// How many times discovery was started.
  int discoveryStarts = 0;

  /// How many times discovery was stopped.
  int discoveryStops = 0;

  /// Makes the next [startDiscovery] end in
  /// [CastDiscoveryState.unavailable].
  void simulateUnavailable() => _unavailable = true;

  @override
  CastDiscoveryState get discoveryState => _discovery;

  @override
  Stream<CastDiscoveryState> get discoveryStateChanges =>
      _discoveryChanges.stream;

  @override
  Future<void> startDiscovery() async {
    discoveryStarts++;
    calls.add('startDiscovery');
    if (_unavailable) {
      _setDiscovery(CastDiscoveryState.unavailable);
      return;
    }
    if (_discovery == CastDiscoveryState.scanning) return;
    _setDiscovery(CastDiscoveryState.scanning);
    _syncFromNetwork();
  }

  @override
  Future<void> stopDiscovery() async {
    discoveryStops++;
    calls.add('stopDiscovery');
    if (_discovery != CastDiscoveryState.scanning) return;
    _setDiscovery(CastDiscoveryState.idle);
    if (_network != null) _syncFromNetwork();
  }

  void _setDiscovery(CastDiscoveryState next) {
    if (_discovery == next) return;
    _discovery = next;
    if (!_discoveryChanges.isClosed) _discoveryChanges.add(next);
  }

  void _networkChanged() {
    if (_discovery == CastDiscoveryState.scanning) _syncFromNetwork();
  }

  void _syncFromNetwork() {
    final network = _network;
    if (network == null) return;
    final session = connected;
    final next = _discovery == CastDiscoveryState.scanning
        ? network.receivers
        // The receiver of a running session stays listed.
        : [?session];
    if (_sameList(next, _devices)) return;
    _devices
      ..clear()
      ..addAll(next);
    if (connected != null && !_devices.contains(connected)) {
      connected = null;
      _setConnection(RemoteConnection.disconnected);
    }
    if (!_deviceChanges.isClosed) _deviceChanges.add(devices);
  }

  static bool _sameList(List<RemoteDevice> a, List<RemoteDevice> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// The calls made on the client, in order ("connect:kitchen").
  final List<String> calls = [];

  /// The device a session is connected to, or null.
  @override
  FakeCastDevice? connected;

  /// The speakers found now.
  @override
  List<FakeCastDevice> get devices => List.unmodifiable(_devices);

  /// The speakers found, after each change. A broadcast stream.
  @override
  Stream<List<FakeCastDevice>> get devicesChanges => _deviceChanges.stream;

  /// The status the receiver reports during a session. A broadcast stream.
  @override
  Stream<FakeCastStatus> get status => _statuses.stream;

  /// A speaker comes online.
  void addDevice(FakeCastDevice device) {
    if (_devices.contains(device)) return;
    _devices.add(device);
    _deviceChanges.add(devices);
  }

  /// A speaker goes offline; a session on it is lost.
  void removeDevice(String id) {
    final before = _devices.length;
    _devices.removeWhere((d) => d.id == id);
    if (_devices.length == before) return;
    final lost = connected?.id == id;
    if (lost) connected = null;
    _deviceChanges.add(devices);
    if (lost) _setConnection(RemoteConnection.disconnected);
  }

  /// The list becomes empty although a session runs, as when a client drops
  /// every speaker at the end of discovery.
  void emptyList() {
    _devices.clear();
    _deviceChanges.add(devices);
  }

  @override
  RemoteConnection get connection => _connection;

  @override
  Stream<RemoteConnection> get connectionChanges => _connections.stream;

  void _setConnection(RemoteConnection next) {
    if (_connection == next || _connections.isClosed) return;
    _connection = next;
    _connections.add(next);
  }

  /// The network drops: the receiver plays on, its reports are lost and
  /// calls fail.
  void dropConnection() => _setConnection(RemoteConnection.reconnecting);

  /// The network is back and so is the session.
  void restoreConnection() => _setConnection(RemoteConnection.connected);

  /// The session ends on the receiver's side; the speaker stays listed.
  void endSession() {
    connected = null;
    _setConnection(RemoteConnection.disconnected);
    if (!_deviceChanges.isClosed) _deviceChanges.add(devices);
  }

  Future<void> _call(
    String name,
    String record,
    void Function(SimulatedCastReceiver receiver) effect,
  ) async {
    calls.add(record);
    await gate?.call(name);
    if (refuse.contains(name)) throw StateError('$name refused');
    final receiver = this.receiver;
    if (receiver == null) return;
    if (_connection != RemoteConnection.connected) {
      throw StateError('$name: not connected');
    }
    effect(receiver);
  }

  @override
  Future<FakeCastStatus?> requestStatus() async {
    FakeCastStatus? answer;
    await _call('requestStatus', 'requestStatus', (r) => answer = r.status);
    return answer;
  }

  /// Scripts a status report from the receiver.
  void report(FakeCastStatus value) => _statuses.add(value);

  /// Starts a session on [id].
  @override
  Future<void> connect(String id, {bool takeOver = false}) async {
    calls.add(takeOver ? 'connect:$id:takeover' : 'connect:$id');
    await gate?.call('connect');
    if (refuse.contains('connect')) throw StateError('connect refused');
    if (!_devices.any((d) => d.id == id)) throw StateError('not found');
    if (busy.contains(id)) {
      if (!takeOver) throw const RemoteReceiverBusy();
      busy.remove(id);
    }
    connected = _devices.firstWhere((d) => d.id == id);
    _setConnection(RemoteConnection.connected);
  }

  /// The content type of the last [load].
  String? loadedContentType;

  /// Loads [url] at [position].
  @override
  Future<void> load(Uri url, Duration position, {String? contentType}) {
    loadedContentType = contentType;
    return _call(
      'load',
      'load:$url@${position.inMilliseconds}',
      (r) => r.load(url, position),
    );
  }

  /// Plays.
  @override
  Future<void> play() => _call('play', 'play', (r) => r.play());

  /// Pauses.
  @override
  Future<void> pause() => _call('pause', 'pause', (r) => r.pause());

  /// Seeks to [position].
  @override
  Future<void> seek(Duration position) =>
      _call('seek', 'seek:${position.inMilliseconds}', (r) => r.seek(position));

  /// Sets the playback [rate].
  @override
  Future<void> setRate(double rate) =>
      _call('setRate', 'rate:$rate', (r) => r.setRate(rate));

  /// Sets the receiver [volume] from 0 to 1.
  @override
  Future<void> setVolume(double volume) =>
      _call('setVolume', 'volume:$volume', (r) => r.setVolume(volume));

  /// Ends the session.
  @override
  Future<void> disconnect({bool stopReceiver = true}) async {
    calls.add(stopReceiver ? 'disconnect' : 'leave');
    await gate?.call('disconnect');
    if (refuse.contains('disconnect')) throw StateError('disconnect refused');
    // A receiver that cannot be reached plays on.
    if (stopReceiver && _connection == RemoteConnection.connected) {
      receiver?.stop();
    }
    connected = null;
    _setConnection(RemoteConnection.disconnected);
  }

  /// What [endLeftover] answers.
  CastLeftover leftover = CastLeftover.none;

  /// When set, [endLeftover] waits for it.
  Future<void>? leftoverGate;

  @override
  Future<CastLeftover> endLeftover() async {
    calls.add('endLeftover');
    await leftoverGate;
    if (leftover == CastLeftover.ended) receiver?.stop();
    return leftover;
  }

  /// The address [receiverAddress] answers for every speaker.
  String? address = '127.0.0.1';

  @override
  Future<String?> receiverAddress(String id) async => address;

  /// Closes the streams.
  Future<void> dispose() async {
    await _discoveryChanges.close();
    await _deviceChanges.close();
    await _statuses.close();
    await _connections.close();
  }
}
