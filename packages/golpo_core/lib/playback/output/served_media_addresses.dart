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
/// It may take time (a linked document is opened by the platform); a throw
/// means the file cannot be offered.
typedef CastMediaOf = FutureOr<CastMedia> Function(BackendSource source);

/// The formats of `sources`, as [RemoteMediaAddresses.formatsOf] answers them.
typedef CastFormatsOf = Future<List<String>> Function(
  List<BackendSource> sources,
);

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
  /// was made with. [formatsOf] is needed where a location does not end in the
  /// file's extension (a linked document); [mediaOf] must then give the media a
  /// name of the same format.
  ServedMediaAddresses({
    required this._server,
    required this._network,
    required this._receiverAddress,
    CastMediaOf? mediaOf,
    CastFormatsOf? formatsOf,
  }) : _mediaOf = mediaOf ?? _fileOf,
       _formatsOf = formatsOf ?? _extensionsOf,
       _address = _network.wifiAddress {
    _subscription = _network.wifiAddressChanges.listen(_onWifiAddress);
  }

  final LocalFileServer _server;
  final LocalNetworkMonitor _network;
  final ReceiverAddressOf _receiverAddress;
  final CastMediaOf _mediaOf;
  final CastFormatsOf _formatsOf;
  final _changes = StreamController<bool>.broadcast(sync: true);
  late final StreamSubscription<String?> _subscription;
  String? _address;
  String? _servedReceiver;
  String? _servedLocation;

  /// Bumped by [close], so a file still being prepared then is not served
  /// after the session is over.
  int _closes = 0;

  static CastMedia _fileOf(BackendSource source) {
    final location = source.location;
    final uri = Uri.tryParse(location);
    return CastFileMedia(
      uri != null && uri.scheme == 'file' ? uri.toFilePath() : location,
    );
  }

  static Future<List<String>> _extensionsOf(
    List<BackendSource> sources,
  ) async => [
    for (final source in sources)
      CastReceiverFormats.extensionOf(source.location).toLowerCase(),
  ];

  @override
  Future<List<String>> formatsOf(List<BackendSource> sources) =>
      _formatsOf(sources);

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
    final closes = _closes;
    final address = await _receiverAddress(receiver);
    if (address == null) {
      throw const CastServingUnavailable('the receiver address is not known');
    }
    // Replaces the session of the file before: only one file is reachable.
    final media = await _mediaOf(source);
    final CastFileSession session;
    try {
      if (closes != _closes) throw _over;
      session = await _server.start(receiverAddress: address, files: [media]);
    } on Object {
      // Until a session is returned the source is still ours to release.
      if (media is CastDecryptedMedia) await media.source.close();
      rethrow;
    }
    if (closes != _closes) {
      await session.stop();
      throw _over;
    }
    _servedReceiver = receiver.id;
    _servedLocation = source.location;
    return session.urlFor(0);
  }

  static const _over = CastServingUnavailable('the session is over');

  @override
  Future<void> close() async {
    _closes++;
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
