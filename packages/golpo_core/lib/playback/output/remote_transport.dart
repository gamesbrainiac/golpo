/// The transport a remote output (a Cast receiver) plays through (add-playback
/// task 7.2; design decision 15).
library;

import 'dart:async';

/// One remote receiver found on the network.
final class RemoteDevice {
  /// Creates a device with a stable [id] and a display [name].
  const RemoteDevice({required this.id, required this.name});

  /// The receiver id.
  final String id;

  /// The name the picker shows ("Kitchen").
  final String name;

  @override
  bool operator ==(Object other) =>
      other is RemoteDevice && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);

  @override
  String toString() => 'RemoteDevice($id, $name)';
}

/// What a receiver reports back while a session runs.
final class RemoteStatus {
  /// Creates a status.
  const RemoteStatus({
    required this.position,
    required this.playing,
    this.rate = 1,
    this.volume = 1,
  });

  /// The receiver's playback position in the loaded item.
  final Duration position;

  /// Whether the receiver is playing.
  final bool playing;

  /// The playback rate the receiver reports (it may differ from the one asked
  /// for).
  final double rate;

  /// The receiver volume from 0 to 1.
  final double volume;
}

/// The calls the remote backend makes on a receiver. Task 7.8's `CastClient`
/// implements it (the Android local-output picker needs none: the coordinator
/// takes a null transport there).
abstract interface class RemoteTransport {
  /// The receivers found now.
  List<RemoteDevice> get devices;

  /// The receivers found, after each change. A broadcast stream.
  Stream<List<RemoteDevice>> get devicesChanges;

  /// The receiver a session is connected to, or null.
  RemoteDevice? get connected;

  /// The status the receiver reports during a session. A broadcast stream.
  Stream<RemoteStatus> get status;

  /// Starts a session on the receiver [id].
  Future<void> connect(String id);

  /// Loads [url] at [position].
  Future<void> load(Uri url, Duration position);

  /// Plays.
  Future<void> play();

  /// Pauses.
  Future<void> pause();

  /// Seeks to [position].
  Future<void> seek(Duration position);

  /// Sets the playback [rate].
  Future<void> setRate(double rate);

  /// Sets the receiver [volume] from 0 to 1.
  Future<void> setVolume(double volume);

  /// Ends the session.
  Future<void> disconnect();
}
