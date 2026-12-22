/// The production [TransferConnectionPolicy] of the Dart range engine
/// (add-search-and-downloads task 3.7; design "Security"; downloads spec,
/// "Transfer network security"). It applies the plugin host's `host.fetch`
/// rules (add-plugin-runtime task 3.3) to every hop of a transfer, using
/// the same code: [DomainAllowlist.checkedUri] for the URL and
/// [classifyAddress] for the resolved addresses.
///
/// ## One hop ([SecureTransferPolicy.check])
///
/// 1. The target must be `https` with no userinfo, the default port (443)
///    and a host on the request's allowlist after IDNA, case and trailing
///    dot normalisation; IP-literal hosts never match. This holds for hop 0
///    and for every redirect target, checked before anything is resolved.
///    A refusal fails the transfer as `unsafeLink`.
/// 2. The normalised host is resolved once through the [HostResolver]. If
///    ANY returned address is not public (loopback, private, CGNAT,
///    link-local, multicast, unspecified, broadcast, reserved,
///    documentation, benchmarking, or an IPv6 form embedding one of those:
///    see `address_policy.dart`), the hop is refused and nothing connects.
///    A failed or empty lookup is a network error ([SocketException]) the
///    engine retries, not a refusal.
/// 3. The answer is [PinnedConnectionAllowed]: the checked host and the
///    vetted addresses. The engine then makes a fresh `HttpClient` for that
///    one hop ([PinnedConnectionAllowed.newClient]) whose
///    `connectionFactory` hands over exactly one connection, made to a
///    vetted address itself (never to the name, so a second DNS answer
///    cannot redirect the socket), with TLS verified against the checked
///    host name (sent as SNI). No proxy, no connection reuse: the client is
///    closed when the hop ends, so a keep-alive connection pinned for one
///    answer can never serve a hop with another.
///
/// The pins live in the decision of one hop, not in shared state, so
/// concurrent transfers to the same host cannot overwrite each other's
/// pins.
///
/// TLS uses [SecurityContext.defaultContext] (the platform's trusted roots)
/// and never accepts a bad certificate. Nothing in `lib/` adds trust to that
/// context or relaxes any rule here; tests that need the plain-HTTP fake
/// server construct their own test-only policy.
library;

import 'dart:async';
import 'dart:io';

import '../../net/address_policy.dart';
import '../../net/pinned_connect.dart';
import '../../net/pinned_tls_socket.dart';
import '../download_limits.dart';
import '../transfer_connection_policy.dart';
import '../transfer_engine.dart';

/// The production policy. See the library comment.
final class SecureTransferPolicy implements TransferConnectionPolicy {
  const SecureTransferPolicy({
    this._resolver = const SystemHostResolver(),
    this._connector = const SystemPinnedConnector(),
  });

  final HostResolver _resolver;
  final PinnedConnector _connector;

  @override
  Future<ConnectionDecision> check(
    TransferRequest request,
    Uri target, {
    required int hop,
  }) async {
    final refusal = urlRefusal(request, target);
    if (refusal != null) return ConnectionRefused(refusal);
    final host = request.allowlist.checkedUri(target)!.host;
    final List<InternetAddress> addresses;
    try {
      addresses = await _resolver
          .lookup(host)
          .timeout(DownloadLimits.transferDnsTimeout);
    } on TimeoutException {
      throw const SocketException('name lookup timed out');
    } on SocketException {
      rethrow;
    } on Object catch (e) {
      throw SocketException('name lookup failed (${e.runtimeType})');
    }
    if (addresses.isEmpty) {
      throw const SocketException('name lookup returned no address');
    }
    for (final address in addresses) {
      final category = classifyAddress(address);
      if (!category.isPublic) {
        return ConnectionRefused(
          'the host resolved to a ${category.name} address',
        );
      }
    }
    return PinnedConnectionAllowed._(
      host,
      List.unmodifiable(
        addresses.take(DownloadLimits.maxTransferResolvedAddresses),
      ),
      _connector,
    );
  }

  /// Why [target] may not be requested for [request] before any lookup, or
  /// null when the URL itself is acceptable: `https`, no userinfo, the
  /// default port, not an IP literal, and on the request's allowlist.
  static String? urlRefusal(TransferRequest request, Uri target) {
    if (target.scheme != 'https') return 'not an https link';
    if (target.userInfo.isNotEmpty) return 'a link with credentials';
    if (target.hasPort && target.port != DownloadLimits.transferHttpsPort) {
      return 'a link to a non-default port';
    }
    if (InternetAddress.tryParse(target.host) != null) {
      return 'a link to an address instead of a host name';
    }
    if (request.allowlist.checkedUri(target) == null) {
      return 'a host not on the plugin\'s allowlist';
    }
    return null;
  }
}

/// [ConnectionAllowed] with the pins of one hop: connect only to
/// [addresses], verifying TLS for [host].
final class PinnedConnectionAllowed extends ConnectionAllowed {
  PinnedConnectionAllowed._(this.host, this.addresses, this._connector);

  /// The normalised host name that was checked; the request goes to it.
  final String host;

  /// The vetted addresses, in the resolver's order.
  final List<InternetAddress> addresses;

  final PinnedConnector _connector;

  /// [target] with its host replaced by the checked [host].
  Uri pinnedUrl(Uri target) => target.replace(host: host);

  /// A fresh client for this hop only: no proxy, no automatic
  /// decompression, and a `connectionFactory` that hands over one
  /// connection to a vetted address for `https://<host>:443` and refuses
  /// every other request (a second connection, another host, a proxy).
  /// Close it when the hop ends.
  HttpClient newClient() {
    final client = HttpClient()
      ..findProxy = ((_) => 'DIRECT')
      ..autoUncompress = false
      ..userAgent = null
      ..maxConnectionsPerHost = 1
      ..connectionTimeout = DownloadLimits.transferConnectTimeout;
    var handedOver = false;
    client.connectionFactory = (target, proxyHost, proxyPort) {
      if (handedOver ||
          proxyHost != null ||
          target.scheme != 'https' ||
          target.host != host ||
          target.port != DownloadLimits.transferHttpsPort) {
        return Future.error(
          const SocketException('refused an unvetted connection'),
        );
      }
      handedOver = true;
      return Future.value(connect());
    };
    return client;
  }

  /// Connects to the first vetted address that accepts and secures the
  /// socket for [host]. Cancelling closes whatever is pending, including a
  /// socket mid-handshake. A connect failure is a [SocketException]; a TLS
  /// or certificate failure a [TlsException].
  ConnectionTask<Socket> connect() {
    var cancelled = false;
    PendingConnection? pending;
    RawSocket? raw;
    Future<Socket> run() async {
      Object? lastError;
      for (final address in addresses) {
        if (cancelled) break;
        final attempt = pending = _connector.startConnect(
          address,
          DownloadLimits.transferHttpsPort,
        );
        try {
          raw = await attempt.socket;
          break;
        } on Object catch (e) {
          lastError = e;
        }
      }
      final socket = raw;
      if (cancelled) {
        await socket?.close();
        throw const SocketException('connection cancelled');
      }
      if (socket == null) {
        throw SocketException('could not connect (${lastError.runtimeType})');
      }
      final secure = await RawSecureSocket.secure(
        socket,
        host: host,
        onBadCertificate: _neverTrust,
        supportedProtocols: const ['http/1.1'],
      );
      if (cancelled) {
        await secure.close();
        throw const SocketException('connection cancelled');
      }
      return PinnedTlsSocket(secure);
    }

    return ConnectionTask.fromSocket(run(), () {
      cancelled = true;
      pending?.cancel();
      unawaited(raw?.close().then((_) {}, onError: (Object _) {}));
    });
  }
}

bool _neverTrust(X509Certificate certificate) => false;
