/// A hermetic HTTPS world for the secure HTTP client's tests (task 3.3):
/// a loopback TLS server presenting a TEST ONLY certificate, a relay in
/// front of it that records the SNI of every ClientHello and tracks which
/// client connections are still open, a fake resolver and a connector that
/// records the vetted address it was asked for and routes every connection
/// to the relay. Nothing here touches the real network or real DNS.
///
/// The test CA (minted by `test_certificates.dart` from the TEST ONLY keys
/// in `test/fixtures/tls/`) is trusted only by the [SecurityContext] built
/// here and passed to the client as `trustedRootsForTesting`.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import 'test_certificates.dart';

/// A context trusting only the TEST ONLY CA.
SecurityContext testCaContext() =>
    SecurityContext(withTrustedRoots: false)
      ..setTrustedCertificatesBytes(TestCertificates.instance.caPem);

/// Makes this process also trust the TEST ONLY CA wherever no context is
/// given, as the download engine's production policy verifies.
void trustTestCaInThisProcess() => SecurityContext.defaultContext
    .setTrustedCertificatesBytes(TestCertificates.instance.caPem);

/// The development-host settings every harness client carries (task 4.14):
/// the configured address is loopback and the development CA is the TEST
/// ONLY "untrusted" CA. They take effect only in a run with
/// `-DGOLPO_DEV_HOSTS=true` (`tools/test.sh` runs the client's tests that
/// way too), and then only for the development names, which no test here
/// uses: so every protection these tests prove is also proved with the
/// development path switched on, for hosts that are not on its list.
DevHostOverrides harnessDevHosts() => DevHostOverrides(
  address: '127.0.0.1',
  caPem: utf8.decode(TestCertificates.instance.untrustedCaPem),
);

/// The names the `example` leaf covers.
const exampleHosts = [
  'example.org',
  'api.example.org',
  'cdn.example.org',
  'www.example.org',
  'example.net',
  'cdn.example.net',
  'archive.org',
  'librivox.org',
  'gutenberg.org',
  'www.gutenberg.org',
  'openlibrary.org',
  'covers.openlibrary.org',
  'x7.cdn-of-the-day.net',
  'allowed.example',
  'api.anthropic.com',
  'api.openai.com',
];

/// A server context presenting the TEST ONLY leaf [name]: `example` (the
/// [exampleHosts], by the test CA), `wrong-host` (`wrong.example` only),
/// `expired` (example.org, expired yesterday) or `untrusted` (example.org,
/// by a CA no test trusts).
SecurityContext serverContext(String name) {
  final certs = TestCertificates.instance;
  final chain = switch (name) {
    'example' => certs.leafPem(exampleHosts),
    'wrong-host' => certs.leafPem(['wrong.example']),
    'expired' => certs.leafPem(['example.org'], expired: true),
    'untrusted' => certs.leafPem(['example.org'], untrusted: true),
    _ => throw ArgumentError.value(name, 'name'),
  };
  return SecurityContext()
    ..useCertificateChainBytes(chain)
    ..usePrivateKeyBytes(certs.leafKeyPem);
}

/// An address that classifies as public; never actually contacted (the
/// connector routes everything to loopback).
final publicAddress = InternetAddress('93.184.215.14');

/// A second public address.
final otherPublicAddress = InternetAddress(
  '2606:2800:21f:cb07:6820:80da:af6b:8b2c',
);

/// One request the server received.
final class ReceivedRequest {
  ReceivedRequest(this.method, this.host, this.path, this.headers, this.body);

  final String method;

  /// The `Host` header as received.
  final String host;
  final String path;

  /// Lowercase names.
  final Map<String, List<String>> headers;
  final List<int> body;

  String? header(String name) => headers[name]?.join(', ');
}

typedef Handler = FutureOr<void> Function(HttpRequest request);

/// Answers DNS questions from a table; records every question.
final class FakeResolver implements HostResolver {
  final answers = <String, List<InternetAddress> Function()>{};
  final lookups = <String>[];

  /// Used when [answers] has nothing for a name.
  List<InternetAddress> Function() fallback = () => [publicAddress];

  void answer(String host, List<InternetAddress> addresses) =>
      answers[host] = () => addresses;

  @override
  Future<List<InternetAddress>> lookup(String host) async {
    lookups.add(host);
    return (answers[host] ?? fallback)();
  }
}

/// Records the vetted address of every connection and routes it to
/// [route] (by default the relay of the harness).
final class RecordingConnector implements PinnedConnector {
  RecordingConnector(this.route);

  /// The loopback port a connection to an address goes to.
  int Function(InternetAddress address) route;
  final connected = <InternetAddress>[];
  final ports = <int>[];

  /// When set, connecting waits for it (to cancel mid-connect).
  Completer<void>? gate;

  /// Addresses that refuse connections.
  final refused = <InternetAddress>{};
  var cancels = 0;

  @override
  PendingConnection startConnect(InternetAddress address, int port) {
    connected.add(address);
    ports.add(port);
    if (refused.contains(address)) {
      return PendingConnection(
        Future<RawSocket>(() => throw const SocketException('refused (test)')),
        () {},
      );
    }
    final gate = this.gate;
    final socket = () async {
      if (gate != null) await gate.future;
      return RawSocket.connect(InternetAddress.loopbackIPv4, route(address));
    }();
    // Like a real connect that has already succeeded at the OS level:
    // cancel is recorded but cannot stop the socket from arriving, so the
    // client must close a late socket itself.
    return PendingConnection(socket, () => cancels++);
  }
}

/// A TCP relay in front of a server: records the SNI name of each
/// ClientHello and tracks open client connections.
final class Relay {
  Relay._(this._server, this.upstreamPort);

  static Future<Relay> start(int upstreamPort) async {
    final relay = Relay._(
      await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
      upstreamPort,
    );
    relay._server.listen(relay._accept);
    return relay;
  }

  final ServerSocket _server;

  /// Where connections are forwarded; 0 = accept and never answer.
  int upstreamPort;
  final sniNames = <String?>[];
  var accepted = 0;
  var open = 0;
  final _sockets = <Socket>{};
  Completer<void>? _allClosed;
  final _acceptedWaiters = <(int, Completer<void>)>[];

  int get port => _server.port;

  /// Completes once no client connection is open.
  Future<void> get allClosed {
    if (open == 0) return Future.value();
    return (_allClosed ??= Completer<void>()).future;
  }

  /// Completes once [n] connections have been accepted in total.
  Future<void> acceptedAtLeast(int n) {
    if (accepted >= n) return Future.value();
    final c = Completer<void>();
    _acceptedWaiters.add((n, c));
    return c.future;
  }

  Future<void> _accept(Socket client) async {
    unawaited(client.done.then((_) {}, onError: (Object _) {}));
    accepted++;
    open++;
    _sockets.add(client);
    for (final (n, c) in [..._acceptedWaiters]) {
      if (accepted >= n) {
        _acceptedWaiters.remove((n, c));
        c.complete();
      }
    }
    final hello = BytesBuilder();
    var sniRecorded = false;
    Socket? upstream;
    if (upstreamPort != 0) {
      upstream = await Socket.connect(
        InternetAddress.loopbackIPv4,
        upstreamPort,
      );
      _sockets.add(upstream);
      unawaited(upstream.done.then((_) {}, onError: (Object _) {}));
      upstream.listen(
        (data) {
          try {
            client.add(data);
          } on Object {
            // The client is gone.
          }
        },
        // close, not destroy: destroy drops bytes still buffered for a slow
        // reader of a large body.
        onDone: () =>
            unawaited(client.close().then((_) {}, onError: (Object _) {})),
        onError: (Object _) => client.destroy(),
      );
    }
    void closed() {
      upstream?.destroy();
      client.destroy();
      if (!_sockets.remove(client)) return;
      open--;
      if (open == 0) {
        _allClosed?.complete();
        _allClosed = null;
      }
    }

    client.listen(
      (data) {
        if (!sniRecorded) {
          hello.add(data);
          final parsed = parseClientHelloSni(hello.toBytes());
          if (parsed.complete) {
            sniNames.add(parsed.name);
            sniRecorded = true;
          }
        }
        try {
          upstream?.add(data);
        } on Object {
          // The server is gone.
        }
      },
      onDone: closed,
      onError: (Object _) => closed(),
    );
  }

  Future<void> close() async {
    await _server.close();
    for (final s in [..._sockets]) {
      s.destroy();
    }
  }
}

/// The server name of a TLS ClientHello in [bytes]: `complete` is false
/// while more bytes are needed; `name` is null when there is no SNI.
({bool complete, String? name}) parseClientHelloSni(Uint8List bytes) {
  if (bytes.length < 5) return (complete: false, name: null);
  final recordLength = (bytes[3] << 8) | bytes[4];
  if (bytes.length < 5 + recordLength) return (complete: false, name: null);
  var i = 5;
  if (bytes[0] != 22 || bytes[i] != 1) return (complete: true, name: null);
  i += 4; // handshake type and length
  i += 2 + 32; // version, random
  i += 1 + bytes[i]; // session id
  i += 2 + ((bytes[i] << 8) | bytes[i + 1]); // cipher suites
  i += 1 + bytes[i]; // compression methods
  final extensionsEnd = i + 2 + ((bytes[i] << 8) | bytes[i + 1]);
  i += 2;
  while (i + 4 <= extensionsEnd) {
    final type = (bytes[i] << 8) | bytes[i + 1];
    final length = (bytes[i + 2] << 8) | bytes[i + 3];
    i += 4;
    if (type == 0) {
      // server_name: list length (2), name type (1), name length (2), name.
      final nameLength = (bytes[i + 3] << 8) | bytes[i + 4];
      return (
        complete: true,
        name: String.fromCharCodes(bytes.sublist(i + 5, i + 5 + nameLength)),
      );
    }
    i += length;
  }
  return (complete: true, name: null);
}

/// The whole world: server, relay, resolver, connector and routes.
final class HttpsHarness {
  HttpsHarness._(this.server, this.relay, this.resolver, this.connector);

  /// Starts a loopback HTTPS server presenting the leaf [certificate].
  static Future<HttpsHarness> start({String certificate = 'example'}) async {
    final server = await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      serverContext(certificate),
    );
    final relay = await Relay.start(server.port);
    final harness = HttpsHarness._(
      server,
      relay,
      FakeResolver(),
      RecordingConnector((_) => relay.port),
    );
    server.listen(harness._serve, onError: (Object _) {});
    return harness;
  }

  final HttpServer server;
  final Relay relay;
  final FakeResolver resolver;
  final RecordingConnector connector;

  /// Handlers by `host/path` (path without query), as received.
  final routes = <String, Handler>{};
  final requests = <ReceivedRequest>[];
  final _openResponses = <HttpResponse>{};

  /// A client for a plugin with [allowlist] (`*` included), wired to this
  /// world.
  SecureHttpClient client(
    List<String> allowlist, {
    SecureHttpTimeouts timeouts = const SecureHttpTimeouts(),
    bool trustTestCa = true,
  }) => SecureHttpClient(
    allowlist: DomainAllowlist.parse(allowlist, allowAnyHost: true),
    resolver: resolver,
    connector: connector,
    timeouts: timeouts,
    trustedRootsForTesting: trustTestCa ? testCaContext() : null,
    developmentHosts: true,
    developmentHostsForTesting: harnessDevHosts(),
  );

  /// Routes `https://host/path` to [handler].
  void on(String url, Handler handler) {
    final uri = Uri.parse(url);
    routes['${uri.host}${uri.path}'] = handler;
  }

  /// Routes [url] to a redirect with [status] to [location].
  void redirect(String url, String location, {int status = 302}) =>
      on(url, (r) {
        r.response
          ..statusCode = status
          ..headers.set('location', location);
        return r.response.close();
      });

  /// Routes [url] to a 200 with [body].
  void ok(String url, String body) => on(url, (r) {
    r.response.write(body);
    return r.response.close();
  });

  /// Requests received for [host].
  List<ReceivedRequest> requestsTo(String host) => [
    for (final r in requests)
      if (r.host == host) r,
  ];

  Future<void> _serve(HttpRequest request) async {
    final headers = <String, List<String>>{};
    request.headers.forEach((name, values) => headers[name] = values);
    final body = <int>[];
    await request.forEach(body.addAll);
    final host = request.headers.value('host') ?? '';
    requests.add(
      ReceivedRequest(request.method, host, request.uri.path, headers, body),
    );
    final handler = routes['$host${request.uri.path}'];
    _openResponses.add(request.response);
    try {
      if (handler == null) {
        request.response.statusCode = 404;
        await request.response.close();
      } else {
        await handler(request);
      }
    } on Object {
      // The client went away.
    } finally {
      _openResponses.remove(request.response);
    }
  }

  Future<void> close() async {
    await relay.close();
    await server.close(force: true);
  }
}

/// Starts a TEST ONLY TLS server presenting [certificate] that hands every
/// accepted connection to [onConnection] (for raw protocol tricks).
Future<SecureServerSocket> rawTlsServer(
  void Function(SecureSocket socket) onConnection, {
  String certificate = 'example',
}) async {
  final server = await SecureServerSocket.bind(
    InternetAddress.loopbackIPv4,
    0,
    serverContext(certificate),
  );
  server.listen((socket) {
    unawaited(socket.done.then((_) {}, onError: (Object _) {}));
    onConnection(socket);
  }, onError: (Object _) {});
  return server;
}
