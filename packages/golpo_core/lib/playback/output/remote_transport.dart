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

/// Whether a session with a receiver exists and can be used.
enum RemoteConnection {
  /// No session: never started, ended by Golpo, or ended by the receiver
  /// (stopped, unplugged, taken over by another app).
  disconnected,

  /// A session runs and commands reach the receiver.
  connected,

  /// The session still exists but the receiver cannot be reached (the network
  /// dropped). The transport keeps trying by itself and goes back to
  /// [connected] for the same session, or to [disconnected].
  reconnecting,
}

/// Thrown by [RemoteTransport.connect] when the receiver plays for another
/// app and the call did not ask to take it over (add-playback task 7.14).
final class RemoteReceiverBusy implements Exception {
  /// Creates the error.
  const RemoteReceiverBusy();

  @override
  String toString() => 'RemoteReceiverBusy';
}

/// What the receiver does with the loaded item.
enum RemoteItemState {
  /// The item is loaded and plays or is paused.
  loaded,

  /// The item waits for data.
  buffering,

  /// The item played to its end. The reported position means nothing.
  finished,

  /// The receiver gave the item up (it cannot fetch or decode it). The
  /// reported position means nothing.
  failed,
}

/// What a receiver reports back while a session runs.
final class RemoteStatus {
  /// Creates a status.
  const RemoteStatus({
    required this.position,
    required this.playing,
    this.rate = 1,
    this.volume = 1,
    this.item = RemoteItemState.loaded,
    this.url,
    this.duration,
  });

  /// The receiver's playback position in the loaded item.
  final Duration position;

  /// Whether the receiver is playing, also while it buffers in order to play.
  final bool playing;

  /// The playback rate the receiver reports (it may differ from the one asked
  /// for).
  final double rate;

  /// The receiver volume from 0 to 1.
  final double volume;

  /// What the receiver does with the item.
  final RemoteItemState item;

  /// The address of the item this is about, or null when the receiver does
  /// not say. It tells a late report about the previous file from one about
  /// the current file.
  final Uri? url;

  /// The length of the item, or null while the receiver does not know it.
  final Duration? duration;

  @override
  String toString() =>
      'RemoteStatus($position, playing: $playing, rate: $rate, '
      'volume: $volume, ${item.name})';
}

/// The calls the remote backend makes on a receiver. Task 7.8's `CastClient`
/// implements it (the Android local-output picker needs none: the coordinator
/// takes a null transport there).
///
/// Every command completes when the receiver has accepted it and throws when
/// it did not. A transport never starts or resumes a session by itself at
/// launch (spec "No automatic cast").
abstract interface class RemoteTransport {
  /// The receivers found now.
  List<RemoteDevice> get devices;

  /// The receivers found, after each change, and once when a session ends. A
  /// broadcast stream.
  Stream<List<RemoteDevice>> get devicesChanges;

  /// The receiver a session is connected to (also while it reconnects), or
  /// null.
  RemoteDevice? get connected;

  /// Whether the session can be used now.
  RemoteConnection get connection;

  /// [connection] after each change. A broadcast stream.
  Stream<RemoteConnection> get connectionChanges;

  /// The status the receiver reports during a session: on every change and
  /// about once a second while it plays. A broadcast stream. Reports may be
  /// late: the listener must not trust one that contradicts what it asked for
  /// (see [requestStatus]).
  Stream<RemoteStatus> get status;

  /// Asks the receiver for its status now. The answer reflects every command
  /// that completed before the call. Null when nothing is loaded.
  Future<RemoteStatus?> requestStatus();

  /// Starts a session on the receiver [id].
  ///
  /// A receiver that plays for another app is not taken from it: the call
  /// throws [RemoteReceiverBusy] and nothing changes there. The listener may
  /// then choose to take it over, which is the same call with [takeOver].
  Future<void> connect(String id, {bool takeOver = false});

  /// Loads [url] at [position], paused. The rate goes back to 1.
  /// [contentType] is the MIME type of the file where it is known: the Cast
  /// protocol asks for one, and the address of a served file does not tell it.
  Future<void> load(Uri url, Duration position, {String? contentType});

  /// Plays.
  Future<void> play();

  /// Pauses.
  Future<void> pause();

  /// Seeks to [position].
  Future<void> seek(Duration position);

  /// Sets the playback [rate]. A receiver may clamp or ignore it; the next
  /// status says which rate it uses.
  Future<void> setRate(double rate);

  /// Sets the receiver [volume] from 0 to 1.
  Future<void> setVolume(double volume);

  /// Ends the session, or a [connect] still under way. With [stopReceiver]
  /// what the receiver plays stops too; without it Golpo only leaves (another
  /// app took the receiver over).
  Future<void> disconnect({bool stopReceiver = true});
}
