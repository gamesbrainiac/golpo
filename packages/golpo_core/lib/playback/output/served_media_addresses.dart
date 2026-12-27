/// The addresses a Cast receiver fetches the book from: the local file server
/// behind [RemoteMediaAddresses] (add-playback task 7.11; design decision 16).
///
/// Uses `dart:io` through [LocalFileServer], so it is exported from
/// `package:golpo_core/playback_output_io.dart`.
library;

import 'dart:async';

import '../audio_backend.dart';
import 'cast_media.dart';
import 'local_file_server.dart';
import 'local_network_monitor.dart';
import 'remote_audio_backend.dart';
import 'remote_transport.dart';

/// The IP address of [receiver] as text, or null when it is not known. The
/// file server answers this address and no other.
typedef ReceiverAddressOf = Future<String?> Function(RemoteDevice receiver);

/// The file the server hands out for [source]: a file in the clear
/// ([CastFileMedia]) or a decrypted download ([CastDecryptedMedia]).
typedef CastMediaOf = CastMedia Function(BackendSource source);

/// Serves **one file at a time**, the one the receiver plays, to the receiver
/// and to nobody else:
///
/// - A file gets its own server session, so its own port and token. Opening
///   the next file (or the same one again) ends the session of the one before
///   ([CastServingEnd.replaced]): its URL stops working at once, and a file
///   that is not being played is never reachable.
/// - [close] ends it, with the Cast session: the port is closed and no
///   listener remains. Nothing is served before the first [addressOf].
/// - The phone leaving the Wi-Fi network (or changing its address) ends the
///   server session by itself; [networkChanges] says so, and the next
///   [addressOf] makes a new session with a new token.
/// - Whatever the server refuses to serve (no Wi-Fi, a format the receiver
///   cannot play, a receiver address that is not one host) comes out of
///   [addressOf] as a throw.
final class ServedMediaAddresses implements RemoteMediaAddresses {
  /// Creates addresses over [server]. [network] must be the monitor the server
  /// was made with.
  ServedMediaAddresses({
    required this._server,
    required this._network,
    required this._receiverAddress,
    CastMediaOf? mediaOf,
  }) : _mediaOf = mediaOf ?? _fileOf,
       _address = _network.wifiAddress {
    _subscription = _network.wifiAddressChanges.listen(_onWifiAddress);
  }

  final LocalFileServer _server;
  final LocalNetworkMonitor _network;
  final ReceiverAddressOf _receiverAddress;
  final CastMediaOf _mediaOf;
  final _changes = StreamController<bool>.broadcast(sync: true);
  late final StreamSubscription<String?> _subscription;
  String? _address;
  String? _servedReceiver;
  String? _servedLocation;

  static CastMedia _fileOf(BackendSource source) {
    final location = source.location;
    final uri = Uri.tryParse(location);
    return CastFileMedia(
      uri != null && uri.scheme == 'file' ? uri.toFilePath() : location,
    );
  }

  @override
  bool get onNetwork => _network.wifiAddress != null;

  @override
  Stream<bool> get networkChanges => _changes.stream;

  void _onWifiAddress(String? address) {
    final before = _address;
    _address = address;
    if (address == before) return;
    // A new address is a new network as far as a receiver is concerned: what
    // it was given no longer works.
    if (before != null) _changes.add(false);
    if (address != null) _changes.add(true);
  }

  @override
  Future<Uri> addressOf(
    RemoteDevice receiver,
    List<BackendSource> sources,
    int index,
  ) async {
    final source = sources[index];
    final current = _server.current;
    if (current != null &&
        current.isServing &&
        _servedReceiver == receiver.id &&
        _servedLocation == source.location) {
      return current.urlFor(0);
    }
    if (_network.wifiAddress == null) {
      throw const CastServingUnavailable('not on Wi-Fi');
    }
    final address = await _receiverAddress(receiver);
    if (address == null) {
      throw const CastServingUnavailable('the receiver address is not known');
    }
    // Replaces the session of the file before: only one file is reachable.
    final session = await _server.start(
      receiverAddress: address,
      files: [_mediaOf(source)],
    );
    _servedReceiver = receiver.id;
    _servedLocation = source.location;
    return session.urlFor(0);
  }

  @override
  Future<void> close() async {
    _servedReceiver = _servedLocation = null;
    try {
      await _server.stop();
    } on Object {
      // The listener is closed or on its way; nothing more to do.
    }
  }

  /// Ends serving and stops watching the network. Call it when the Cast
  /// session object itself is gone.
  Future<void> dispose() async {
    await close();
    await _subscription.cancel();
    await _changes.close();
  }
}
