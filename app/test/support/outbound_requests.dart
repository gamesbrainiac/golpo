// Records every outbound request a Dart test makes, at the seams all of the
// app's network code passes through (add-open-distribution task 1.16).
//
// Nothing here touches the network: every seam answers with a
// SocketException (or a scripted answer) after recording the request.
//
// The seams:
// - `dart:io` `HttpClient`, through `HttpOverrides` ([OutboundRecorder.httpOverrides]):
//   the downloads engine (`HttpRangeEngine`), covers and every other
//   `HttpClient()` the app, a package or a test creates, including the one
//   `SecureHttpClient` creates for each hop. Redirects the client follows
//   are recorded as requests of their own.
// - `dart:io` `Socket.connect` / `Socket.startConnect`, through `IOOverrides`.
// - `HostResolver` and `PinnedConnector` ([RecordingResolver],
//   [RecordingConnector]): what `SecureHttpClient` (host.fetch, the package
//   fetcher, the cover fetcher) asks for before any connection; only the
//   code that is given these can be observed (production code uses the
//   system ones).
//
// Not observable from a Dart test: `RawSocket.connect`, `InternetAddress.lookup`
// and any request made natively (the Android download service, iOS
// URLSession, the sign-in web view, just_audio's streaming).
import 'dart:async';
import 'dart:io';

import 'package:golpo_core/net_io.dart'
    show HostResolver, PendingConnection, PinnedConnector;

/// One recorded request.
final class OutboundRequest {
  const OutboundRequest(this.seam, this.method, this.uri);

  /// `http`, `socket`, `dns` or `connect`.
  final String seam;
  final String method;

  /// The URL; `dns` and `socket` records carry only a host (and port).
  final Uri uri;

  @override
  String toString() => '$seam $method $uri';
}

/// What counts as the open channel: the releases repository (`owner/name`),
/// its API, raw and Pages addresses, and the hosts GitHub serves release
/// assets from. Host and path are compared case-insensitively.
final class ReleasesChannel {
  ReleasesChannel(String repo)
    : owner = repo.split('/').first.toLowerCase(),
      name = repo.split('/').last.toLowerCase();

  final String owner;
  final String name;

  /// Hosts that exist only to serve release assets (reached through a
  /// redirect from a releases download): forbidden whatever the path.
  static const assetHosts = {
    'objects.githubusercontent.com',
    'release-assets.githubusercontent.com',
    'github-releases.githubusercontent.com',
  };

  /// Hosts that serve the repository under `/owner/name/...`.
  static const _repoPathHosts = {
    'github.com',
    'www.github.com',
    'raw.githubusercontent.com',
    'codeload.github.com',
  };

  static String _host(String host) {
    var h = host.toLowerCase();
    while (h.endsWith('.')) {
      h = h.substring(0, h.length - 1);
    }
    return h;
  }

  /// Whether [prefix] (lower-case segments) starts [segments].
  static bool _startsWith(List<String> segments, List<String> prefix) {
    if (segments.length < prefix.length) return false;
    for (var i = 0; i < prefix.length; i++) {
      if (segments[i] != prefix[i]) return false;
    }
    return true;
  }

  /// Whether a request to [uri] reaches the open channel. A URL with no
  /// path (a DNS question, a bare connection) is judged by its host alone:
  /// any host that can serve the repository counts.
  bool matches(Uri uri) {
    final host = _host(uri.host);
    if (assetHosts.contains(host)) return true;
    final hostOnly = uri.path.isEmpty || uri.path == '/';
    final segments = uri
        .normalizePath()
        .pathSegments
        .where((s) => s.isNotEmpty)
        .map((s) => s.toLowerCase())
        .toList();
    if (host == 'api.github.com') {
      return hostOnly || _startsWith(segments, ['repos', owner, name]);
    }
    if (_repoPathHosts.contains(host)) {
      return hostOnly || _startsWith(segments, [owner, name]);
    }
    if (host == '$owner.github.io') {
      return hostOnly || _startsWith(segments, [name]);
    }
    return false;
  }
}

/// The recorded requests and the seams that fill them.
final class OutboundRecorder {
  OutboundRecorder();

  final List<OutboundRequest> requests = [];

  /// Scripted answers by lower-case host: a redirect to a URL. Every other
  /// request fails with a [SocketException].
  final Map<String, String> redirects = {};

  /// Requests that reach [channel].
  List<OutboundRequest> toChannel(ReleasesChannel channel) => [
    for (final r in requests)
      if (channel.matches(r.uri)) r,
  ];

  void record(String seam, String method, Uri uri) =>
      requests.add(OutboundRequest(seam, method, uri));

  /// Installs the `HttpClient` and `Socket` seams for the rest of the test
  /// file; returns a function that restores the previous ones.
  void Function() install() {
    final previousHttp = HttpOverrides.current;
    final previousIo = IOOverrides.current;
    HttpOverrides.global = _HttpSeam(this);
    IOOverrides.global = _SocketSeam(this);
    return () {
      HttpOverrides.global = previousHttp;
      IOOverrides.global = previousIo;
    };
  }
}

final class _HttpSeam extends HttpOverrides {
  _HttpSeam(this._recorder);
  final OutboundRecorder _recorder;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _RecordingHttpClient(_recorder);
}

final class _SocketSeam extends IOOverrides {
  _SocketSeam(this._recorder);
  final OutboundRecorder _recorder;

  @override
  Future<Socket> socketConnect(
    dynamic host,
    int port, {
    dynamic sourceAddress,
    int sourcePort = 0,
    Duration? timeout,
  }) {
    _recorder.record('socket', 'CONNECT', Uri(host: '$host', port: port));
    return Future.error(const SocketException('no network in tests'));
  }

  @override
  Future<ConnectionTask<Socket>> socketStartConnect(
    dynamic host,
    int port, {
    dynamic sourceAddress,
    int sourcePort = 0,
  }) {
    _recorder.record('socket', 'CONNECT', Uri(host: '$host', port: port));
    return Future.error(const SocketException('no network in tests'));
  }
}

/// A [HostResolver] that records the name and answers one public address.
final class RecordingResolver implements HostResolver {
  RecordingResolver(this._recorder);
  final OutboundRecorder _recorder;

  @override
  Future<List<InternetAddress>> lookup(String host) async {
    _recorder.record('dns', 'LOOKUP', Uri(host: host));
    return [InternetAddress('93.184.216.34')];
  }
}

/// A [PinnedConnector] that records the address and refuses the connection.
final class RecordingConnector implements PinnedConnector {
  RecordingConnector(this._recorder);
  final OutboundRecorder _recorder;

  @override
  PendingConnection startConnect(InternetAddress address, int port) {
    _recorder.record(
      'connect',
      'CONNECT',
      Uri(host: address.address, port: port),
    );
    return PendingConnection(
      Future<RawSocket>.error(const SocketException('no network in tests')),
      () {},
    );
  }
}

// ---------------------------------------------------------------------------
// A fake dart:io HttpClient: records, follows scripted redirects, never connects.

final class _RecordingHttpClient implements HttpClient {
  _RecordingHttpClient(this._recorder);
  final OutboundRecorder _recorder;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _FakeRequest(_recorder, method, url);

  @override
  Future<HttpClientRequest> open(
    String method,
    String host,
    int port,
    String path,
  ) =>
      openUrl(method, Uri(scheme: 'https', host: host, port: port, path: path));

  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);

  @override
  Future<HttpClientRequest> headUrl(Uri url) => openUrl('HEAD', url);

  @override
  Future<HttpClientRequest> postUrl(Uri url) => openUrl('POST', url);

  @override
  Future<HttpClientRequest> putUrl(Uri url) => openUrl('PUT', url);

  @override
  Future<HttpClientRequest> deleteUrl(Uri url) => openUrl('DELETE', url);

  @override
  Future<HttpClientRequest> patchUrl(Uri url) => openUrl('PATCH', url);

  @override
  Future<HttpClientRequest> get(String host, int port, String path) =>
      open('GET', host, port, path);

  @override
  void close({bool force = false}) {}

  // Setters (timeouts, proxy, factories) are accepted and ignored.
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.isSetter) return null;
    throw UnsupportedError('${invocation.memberName} on the recording client');
  }
}

final class _FakeRequest implements HttpClientRequest {
  _FakeRequest(this._recorder, this._method, this._url);
  final OutboundRecorder _recorder;
  final String _method;
  final Uri _url;

  @override
  bool followRedirects = true;
  @override
  int maxRedirects = 5;
  @override
  final HttpHeaders headers = _FakeHeaders();

  @override
  Future<HttpClientResponse> close() async {
    var url = _url;
    var method = _method;
    final hops = <RedirectInfo>[];
    while (true) {
      _recorder.record('http', method, url);
      final target = _recorder.redirects[url.host.toLowerCase()];
      if (target == null) {
        throw const SocketException('no network in tests');
      }
      final next = url.resolve(target);
      if (!followRedirects || hops.length >= maxRedirects) {
        return _FakeResponse(302, next, hops);
      }
      hops.add(_Redirect(302, method, next));
      url = next;
      method = 'GET';
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.isSetter) return null;
    if (invocation.memberName == #add ||
        invocation.memberName == #write ||
        invocation.memberName == #writeln ||
        invocation.memberName == #abort ||
        invocation.memberName == #addError) {
      return null;
    }
    if (invocation.memberName == #flush) return Future<void>.value();
    throw UnsupportedError('${invocation.memberName} on the recording request');
  }
}

final class _Redirect implements RedirectInfo {
  _Redirect(this.statusCode, this.method, this.location);
  @override
  final int statusCode;
  @override
  final String method;
  @override
  final Uri location;
}

final class _FakeHeaders implements HttpHeaders {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

final class _FakeResponse extends Stream<List<int>>
    implements HttpClientResponse {
  _FakeResponse(this.statusCode, this._location, this.redirects);
  final Uri _location;

  @override
  final int statusCode;
  @override
  final List<RedirectInfo> redirects;
  @override
  bool get isRedirect => true;
  @override
  int get contentLength => 0;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => const Stream<List<int>>.empty().listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #headers) return _FakeHeaders();
    throw UnsupportedError(
      '${invocation.memberName} on the recording response ($_location)',
    );
  }
}
