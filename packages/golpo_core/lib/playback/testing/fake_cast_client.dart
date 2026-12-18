/// A scripted Cast client for the `audio-output` scenarios (add-playback
/// task 7.1).
library;

import 'dart:async';

import '../output/cast_client.dart';
import '../output/remote_transport.dart';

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
final class FakeCastClient implements CastClient {
  /// Creates a client, optionally looking at [network].
  FakeCastClient({SimulatedCastNetwork? network}) : _network = network {
    network?._listeners.add(_networkChanged);
  }

  final SimulatedCastNetwork? _network;
  final _devices = <FakeCastDevice>[];
  final _deviceChanges = StreamController<List<FakeCastDevice>>.broadcast();
  final _statuses = StreamController<FakeCastStatus>.broadcast();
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
    final next = _discovery == CastDiscoveryState.scanning
        ? network.receivers
        : const <RemoteDevice>[];
    if (_sameList(next, _devices)) return;
    _devices
      ..clear()
      ..addAll(next);
    if (connected != null && !_devices.contains(connected)) connected = null;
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
    if (connected?.id == id) connected = null;
    _deviceChanges.add(devices);
  }

  /// Scripts a status report from the receiver.
  void report(FakeCastStatus value) => _statuses.add(value);

  /// Starts a session on [id].
  @override
  Future<void> connect(String id) async {
    calls.add('connect:$id');
    connected = _devices.firstWhere((d) => d.id == id);
  }

  /// Loads [url] at [position].
  @override
  Future<void> load(Uri url, Duration position) async =>
      calls.add('load:$url@${position.inMilliseconds}');

  /// Plays.
  @override
  Future<void> play() async => calls.add('play');

  /// Pauses.
  @override
  Future<void> pause() async => calls.add('pause');

  /// Seeks to [position].
  @override
  Future<void> seek(Duration position) async =>
      calls.add('seek:${position.inMilliseconds}');

  /// Sets the playback [rate].
  @override
  Future<void> setRate(double rate) async => calls.add('rate:$rate');

  /// Sets the receiver [volume] from 0 to 1.
  @override
  Future<void> setVolume(double volume) async => calls.add('volume:$volume');

  /// Ends the session.
  @override
  Future<void> disconnect() async {
    calls.add('disconnect');
    connected = null;
  }

  /// Closes the streams.
  Future<void> dispose() async {
    await _discoveryChanges.close();
    await _deviceChanges.close();
    await _statuses.close();
  }
}
