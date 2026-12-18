/// The local file server for Cast (add-playback task 7.10; design decision
/// 16): serves the files of the current Cast session to the receiver only,
/// over the phone's Wi-Fi address, behind a per-session token.
///
/// Uses `dart:io`, so it is exported from `package:golpo_core/playback_output_io.dart`
/// and not from the pure `golpo_core.dart`.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import '../clock.dart';
import 'byte_range.dart';
import 'cast_media.dart';
import 'cast_serving_limits.dart';
import 'local_network_monitor.dart';

/// Why a session stopped serving.
enum CastServingEnd {
  /// The Cast session ended ([CastFileSession.stop]).
  sessionEnded,

  /// The session token's lifetime ([CastServingLimits.tokenLifetime]) passed.
  tokenExpired,

  /// The phone left the Wi-Fi network or its Wi-Fi address changed.
  networkLost,

  /// A new session started on the same server.
  replaced,
}

/// Thrown by [LocalFileServer.start] when the phone has no address the server
/// may listen on.
final class CastServingUnavailable implements Exception {
  /// Creates the error with a [reason] for diagnostics.
  const CastServingUnavailable(this.reason);

  /// Why serving is not possible ("not on Wi-Fi").
  final String reason;

  @override
  String toString() => 'CastServingUnavailable: $reason';
}

/// Starts one [CastFileSession] at a time for the Cast session.
///
/// Security rules (design decision 16):
///
/// - Listens only on the phone's Wi-Fi address from [LocalNetworkMonitor], on
///   a random port, and refuses to start on a wildcard, multicast or
///   non-private address (it never listens on every interface).
/// - Serves only `/s/<token>/<n>`: a 128-bit random token per session,
///   compared in constant time, and the index of one of the session's files.
///   No path is ever taken from a request.
/// - Answers only the receiver's address. Every request from another address,
///   with a wrong or missing token, a bad index or any extra path or query
///   gets the same empty 404 and the connection is closed.
/// - Stops (closing the port and every connection) when the session ends,
///   when the token expires, when Wi-Fi is lost or its address changes, and
///   when a new session starts.
/// - Never logs anything; [CastFileSession.toString] leaves the token out.
///
/// Cleartext HTTP is what receivers require; the token, the address binding,
/// the receiver-only rule and the session lifetime are what limit it.
final class LocalFileServer {
  /// Creates a server that binds to [network]'s Wi-Fi address and checks
  /// files against [formats].
  LocalFileServer({
    required this._network,
    this._clock = const SystemClock(),
    this._formats = CastReceiverFormats.defaultMediaReceiver,
  });

  final LocalNetworkMonitor _network;
  final Clock _clock;
  final CastReceiverFormats _formats;
  final Random _random = Random.secure();
  Future<void> _queue = Future.value();
  CastFileSession? _current;

  /// The session serving now, or null.
  CastFileSession? get current => _current;

  /// Starts serving [files] to the receiver at [receiverAddress] (its IP
  /// address as text) and returns the session; the URL of file `n` is
  /// [CastFileSession.urlFor].
  ///
  /// A session already serving ends first ([CastServingEnd.replaced]).
  ///
  /// Throws, before anything is served or any port is opened:
  /// [UnsupportedCastFormat] when a file's format is not one the receiver
  /// plays; [CastServingUnavailable] when the phone is not on Wi-Fi or its
  /// address is not a private one; [ArgumentError] for an empty or too long
  /// file list or a receiver address that is not a single host of the same
  /// address family. On a throw the caller still owns the [DecryptingSource]s
  /// in [files]; once a session is returned, the session closes them when it
  /// ends.
  Future<CastFileSession> start({
    required String receiverAddress,
    required List<CastMedia> files,
  }) {
    final result = _queue.then((_) => _start(receiverAddress, files));
    _queue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  /// Ends the current session, if any, as [CastServingEnd.sessionEnded].
  Future<void> stop() async => _current?.stop();

  Future<CastFileSession> _start(
    String receiverAddress,
    List<CastMedia> files,
  ) async {
    if (files.isEmpty || files.length > CastServingLimits.maxFiles) {
      throw ArgumentError.value(
        files.length,
        'files',
        'must hold 1 to ${CastServingLimits.maxFiles}',
      );
    }
    final types = [
      for (final file in files)
        _formats.contentTypeOf(file.fileName) ??
            (throw UnsupportedCastFormat(file.fileName)),
    ];
    final wifi = _network.wifiAddress;
    if (wifi == null) throw const CastServingUnavailable('not on Wi-Fi');
    final bind = InternetAddress.tryParse(wifi);
    if (bind == null || !_mayBind(bind)) {
      throw const CastServingUnavailable('no private Wi-Fi address');
    }
    final receiver = InternetAddress.tryParse(receiverAddress);
    if (receiver == null ||
        receiver.type != bind.type ||
        receiver.isMulticast ||
        _isUnspecified(receiver)) {
      throw ArgumentError.value(
        receiverAddress,
        'receiverAddress',
        'must be one host address of the same family as the Wi-Fi address',
      );
    }
    await _current?._end(CastServingEnd.replaced);
    final server = await HttpServer.bind(bind, 0);
    server
      ..idleTimeout = CastServingLimits.idleTimeout
      ..serverHeader = null
      ..autoCompress = false;
    final session = CastFileSession._(
      server: server,
      token: _newToken(),
      receiver: receiver,
      media: List.unmodifiable(files),
      contentTypes: types,
      clock: _clock,
      network: _network,
      onEnded: (s) {
        if (identical(_current, s)) _current = null;
      },
    );
    _current = session;
    return session;
  }

  String _newToken() {
    final buffer = StringBuffer();
    for (var i = 0; i < CastServingLimits.tokenBytes; i++) {
      // Two hex digits per byte.
      buffer.write(_random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  /// Loopback (tests), link-local and private addresses only: never a
  /// wildcard, a multicast or a public address.
  static bool _mayBind(InternetAddress address) {
    if (address.isMulticast || _isUnspecified(address)) return false;
    if (address.isLoopback || address.isLinkLocal) return true;
    final raw = address.rawAddress;
    if (address.type == InternetAddressType.IPv4) {
      // RFC 1918: 10/8, 172.16/12, 192.168/16.
      return raw[0] == 10 ||
          (raw[0] == 172 && (raw[1] & 0xf0) == 16) ||
          (raw[0] == 192 && raw[1] == 168);
    }
    // RFC 4193 unique local fc00::/7.
    return (raw[0] & 0xfe) == 0xfc;
  }

  static bool _isUnspecified(InternetAddress address) =>
      address.rawAddress.every((b) => b == 0);
}

/// One Cast session's serving: its token, files, receiver and port.
final class CastFileSession {
  CastFileSession._({
    required this._server,
    required this._token,
    required this._receiver,
    required this._media,
    required this._contentTypes,
    required this._clock,
    required LocalNetworkMonitor network,
    required this._onEnded,
  }) : _expiresAt = _clock.now().add(CastServingLimits.tokenLifetime) {
    _expiry = _clock.schedule(
      CastServingLimits.tokenLifetime,
      () => unawaited(_end(CastServingEnd.tokenExpired)),
    );
    _networkChanges = network.wifiAddressChanges.listen(_onWifiAddress);
    _server.listen(
      (request) => unawaited(_handle(request)),
      onError: (Object _) {},
    );
    // The address may have changed between the bind and the subscription.
    _onWifiAddress(network.wifiAddress);
  }

  final HttpServer _server;
  final String _token;
  final InternetAddress _receiver;
  final List<CastMedia> _media;
  final List<String> _contentTypes;
  final Clock _clock;
  final void Function(CastFileSession) _onEnded;
  final DateTime _expiresAt;
  late final Timer _expiry;
  late final StreamSubscription<String?> _networkChanges;
  final _ended = Completer<CastServingEnd>();
  CastServingEnd? _endReason;
  Future<void>? _closing;

  static final _path = RegExp(r'^/s/([^/]*)/([0-9]{1,4})$');

  /// The URL the receiver loads file [index] from:
  /// `http://<wifi address>:<port>/s/<token>/<index>`. Treat it as a secret:
  /// never log it.
  Uri urlFor(int index) {
    RangeError.checkValidIndex(index, _media, 'index');
    return Uri(
      scheme: 'http',
      host: _server.address.address,
      port: _server.port,
      pathSegments: ['s', _token, '$index'],
    );
  }

  /// The number of files served.
  int get fileCount => _media.length;

  /// The port the server listens on.
  int get port => _server.port;

  /// Whether the session still serves (it has not ended).
  bool get isServing => _endReason == null;

  /// Why serving ended, or null while it serves.
  CastServingEnd? get endReason => _endReason;

  /// Completes, after the port and every connection are closed and every
  /// [DecryptingSource] is closed, with the reason serving ended.
  Future<CastServingEnd> get ended => _ended.future;

  /// Ends serving because the Cast session ended. Idempotent.
  Future<void> stop() => _end(CastServingEnd.sessionEnded);

  @override
  String toString() =>
      'CastFileSession(${_media.length} files, '
      '${isServing ? 'serving' : 'ended: ${_endReason!.name}'})';

  void _onWifiAddress(String? address) {
    final now = address == null ? null : InternetAddress.tryParse(address);
    if (now == null || !_sameHost(now, _server.address)) {
      unawaited(_end(CastServingEnd.networkLost));
    }
  }

  Future<void> _end(CastServingEnd reason) {
    final closing = _closing;
    if (closing != null) return closing;
    _endReason = reason;
    _expiry.cancel();
    return _closing = () async {
      await _networkChanges.cancel();
      await _server.close(force: true);
      for (final media in _media) {
        if (media is CastDecryptedMedia) {
          try {
            await media.source.close();
          } on Object {
            // A failing close must not keep the session alive.
          }
        }
      }
      _onEnded(this);
      _ended.complete(reason);
    }();
  }

  Future<void> _handle(HttpRequest request) async {
    try {
      final index = _authorise(request);
      if (index == null) return await _refuse(request, HttpStatus.notFound);
      if (_headerBytes(request.headers) > CastServingLimits.maxHeaderBytes) {
        return await _refuse(request, HttpStatus.requestHeaderFieldsTooLarge);
      }
      final method = request.method;
      if (method != 'GET' && method != 'HEAD') {
        request.response.headers.set(HttpHeaders.allowHeader, 'GET, HEAD');
        return await _refuse(request, HttpStatus.methodNotAllowed);
      }
      await _serve(request, index, head: method == 'HEAD');
    } on Object {
      // The receiver went away mid-body, or the session closed under the
      // request; nothing to report.
      try {
        await request.response.close();
      } on Object {
        // Already closed.
      }
    }
  }

  /// The file index the request may read, or null to answer 404. The checks
  /// run in this order so that nothing about the token is learned from
  /// another address.
  int? _authorise(HttpRequest request) {
    if (!isServing) return null;
    final remote = request.connectionInfo?.remoteAddress;
    if (remote == null || !_sameHost(remote, _receiver)) return null;
    final uri = request.uri;
    if (uri.hasQuery || uri.hasFragment) return null;
    final match = _path.firstMatch(uri.path);
    if (match == null) return null;
    if (!_constantTimeEquals(match.group(1)!, _token)) return null;
    final digits = match.group(2)!;
    final index = int.parse(digits);
    // One spelling per file: no leading zeros.
    if (digits != '$index' || index >= _media.length) return null;
    if (!_clock.now().isBefore(_expiresAt)) {
      unawaited(_end(CastServingEnd.tokenExpired));
      return null;
    }
    return index;
  }

  Future<void> _serve(
    HttpRequest request,
    int index, {
    required bool head,
  }) async {
    final media = _media[index];
    final int length;
    final Stream<List<int>> Function(int start, int end) read;
    switch (media) {
      case CastFileMedia(:final path):
        final file = File(path);
        try {
          length = await file.length();
        } on FileSystemException {
          return _refuse(request, HttpStatus.notFound);
        }
        read = file.openRead;
      case CastDecryptedMedia(:final source):
        length = source.length;
        read = source.read;
    }
    final ranges = request.headers[HttpHeaders.rangeHeader];
    final RangeDecision decision;
    if (ranges != null && ranges.length > 1) {
      decision = const Unsatisfiable();
    } else {
      decision = RangeDecision.of(
        ranges?.single,
        length,
        ifRange: request.headers[HttpHeaders.ifRangeHeader]?.first,
      );
    }
    final response = request.response;
    response.headers
      ..contentType = ContentType.parse(_contentTypes[index])
      ..set(HttpHeaders.acceptRangesHeader, 'bytes')
      ..set(HttpHeaders.cacheControlHeader, 'no-store');
    final int start;
    final int end;
    switch (decision) {
      case FullBody():
        response.statusCode = HttpStatus.ok;
        start = 0;
        end = length;
      case final PartialBody part:
        response
          ..statusCode = HttpStatus.partialContent
          ..headers.set(
            HttpHeaders.contentRangeHeader,
            part.contentRange(length),
          );
        start = part.start;
        end = part.end + 1;
      case Unsatisfiable():
        response.headers.set(
          HttpHeaders.contentRangeHeader,
          Unsatisfiable.contentRange(length),
        );
        return _refuse(request, HttpStatus.requestedRangeNotSatisfiable);
    }
    response.contentLength = end - start;
    // A source is never read once the session has started to close it.
    if (!isServing) return _refuse(request, HttpStatus.notFound);
    if (!head && end > start) await response.addStream(read(start, end));
    await response.close();
  }

  /// An empty answer with [status]; the connection is closed after it.
  static Future<void> _refuse(HttpRequest request, int status) async {
    final response = request.response
      ..statusCode = status
      ..persistentConnection = false
      ..contentLength = 0;
    await response.close();
  }

  static int _headerBytes(HttpHeaders headers) {
    var total = 0;
    headers.forEach((name, values) {
      total += name.length;
      for (final value in values) {
        total += value.length;
      }
    });
    return total;
  }

  static bool _sameHost(InternetAddress a, InternetAddress b) {
    final x = a.rawAddress;
    final y = b.rawAddress;
    if (x.length != y.length) return false;
    for (var i = 0; i < x.length; i++) {
      if (x[i] != y[i]) return false;
    }
    return true;
  }

  /// Compares [a] with [b] in time that depends only on their lengths (the
  /// token's length is public), so response timing reveals no prefix.
  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}
