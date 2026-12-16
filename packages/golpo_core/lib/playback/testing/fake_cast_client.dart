/// A scripted Cast client for the `audio-output` scenarios (add-playback
/// task 7.1).
library;

import 'dart:async';

/// One Cast speaker the fake finds.
final class FakeCastDevice {
  /// Creates a device with a stable [id] and a display [name].
  const FakeCastDevice({required this.id, required this.name});

  /// The receiver id.
  final String id;

  /// The name the picker shows ("Kitchen").
  final String name;

  @override
  bool operator ==(Object other) =>
      other is FakeCastDevice && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);
}

/// What a receiver reports back while a session runs.
final class FakeCastStatus {
  /// Creates a status.
  const FakeCastStatus({
    required this.position,
    required this.playing,
    this.rate = 1,
    this.volume = 1,
  });

  /// The receiver's playback position.
  final Duration position;

  /// Whether the receiver is playing.
  final bool playing;

  /// The playback rate the receiver reports.
  final double rate;

  /// The receiver volume from 0 to 1.
  final double volume;
}

/// A Cast client for tests, with the calls of the design's `CastClient`
/// (discover, connect, load, play, pause, seek, set rate, set volume, status
/// stream, disconnect) as scripted methods. Task 7.8 defines the real
/// `CastClient` interface and makes this fake implement it; until then the
/// scenarios of PLY-704 and PLY-709 drive it directly.
final class FakeCastClient {
  final _devices = <FakeCastDevice>[];
  final _deviceChanges = StreamController<List<FakeCastDevice>>.broadcast();
  final _statuses = StreamController<FakeCastStatus>.broadcast();

  /// The calls made on the client, in order ("connect:kitchen").
  final List<String> calls = [];

  /// The device a session is connected to, or null.
  FakeCastDevice? connected;

  /// The speakers found now.
  List<FakeCastDevice> get devices => List.unmodifiable(_devices);

  /// The speakers found, after each change. A broadcast stream.
  Stream<List<FakeCastDevice>> get devicesChanges => _deviceChanges.stream;

  /// The status the receiver reports during a session. A broadcast stream.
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
  Future<void> connect(String id) async {
    calls.add('connect:$id');
    connected = _devices.firstWhere((d) => d.id == id);
  }

  /// Loads [url] at [position].
  Future<void> load(Uri url, Duration position) async =>
      calls.add('load:$url@${position.inMilliseconds}');

  /// Plays.
  Future<void> play() async => calls.add('play');

  /// Pauses.
  Future<void> pause() async => calls.add('pause');

  /// Seeks to [position].
  Future<void> seek(Duration position) async =>
      calls.add('seek:${position.inMilliseconds}');

  /// Sets the playback [rate].
  Future<void> setRate(double rate) async => calls.add('rate:$rate');

  /// Sets the receiver [volume] from 0 to 1.
  Future<void> setVolume(double volume) async => calls.add('volume:$volume');

  /// Ends the session.
  Future<void> disconnect() async {
    calls.add('disconnect');
    connected = null;
  }

  /// Closes the streams.
  Future<void> dispose() async {
    await _deviceChanges.close();
    await _statuses.close();
  }
}
