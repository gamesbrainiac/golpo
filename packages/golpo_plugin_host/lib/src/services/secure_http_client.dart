/// The secure HTTP client under `host.fetch` (task 3.3 of add-plugin-runtime;
/// design D5; plugin-host-api spec, "Allowlisted fetch" and "Fetch redirect
/// and address safety"). It is the only path by which plugin code reaches
/// the network, so it assumes the plugin, the DNS answer and the server are
/// all hostile.
///
/// ## One request, step by step ([SecureHttpClient.send])
///
/// 1. The method, headers and body are validated ([SecureHttpFailure.invalidRequest]):
///    a known method; header names are RFC 9110 tokens, values carry no
///    CR, LF, NUL or other control character; the headers the client owns
///    ([hostOwnedHeaders]: `Host`, framing, hop-by-hop, `Proxy-*`,
///    `Accept-Encoding`) are refused, never merged; bounded count and size;
///    no body on GET or HEAD.
/// 2. The URL must be `https` ([SecureHttpFailure.insecureScheme]
///    otherwise) and pass [DomainAllowlist.checkedUri]: no userinfo, port
///    443 only, host matching the allowlist after IDNA, case and trailing
///    dot normalisation; IP literals never match, and neither does a local
///    or single-label name, also when the allowlist holds `*`
///    ([SecureHttpFailure.domainNotAllowed]). This happens before any DNS
///    lookup or connection. From here on only the normalised host that was
///    checked is used.
/// 3. The host is resolved in Dart through the [HostResolver]. Every
///    returned address is classified by [classifyAddress]; if any one is
///    not public the request fails with
///    [SecureHttpFailure.addressNotAllowed] and no connection is made
///    (one private answer among public ones is treated as an attack, not
///    skipped).
/// 4. A TCP connection ([RawSocket]) is made through the [PinnedConnector]
///    to a vetted address itself (never to the name, so there is no second
///    resolution to rebind), trying the vetted addresses in order until one
///    connects.
/// 5. TLS is started on that socket with [RawSecureSocket.secure], giving
///    the checked host name as `host`: it is sent as SNI and the
///    certificate is verified against it (never against the IP) by the
///    platform verifier. `onBadCertificate` always returns false, so no
///    certificate error can be overridden. ALPN offers only `http/1.1`. A
///    TLS failure fails the request ([SecureHttpFailure.tlsFailed]); other
///    addresses are not tried. The client keeps the [RawSocket] so an abort
///    can close it mid-handshake (`SecureSocket.secure` would detach it and
///    make the connection unclosable until the server answers); the result
///    is wrapped as a [Socket] by [PinnedTlsSocket].
/// 6. A fresh `dart:io` [HttpClient] is created for this one hop, with its
///    `connectionFactory` handing over exactly that TLS socket once (and
///    refusing any proxy or other URL), `findProxy` fixed to `DIRECT`,
///    redirects off, no persistent connection, no automatic decompression
///    and no default User-Agent. It sends the request with `Host` set from
///    the checked host and `Accept-Encoding: gzip`, and the response head
///    must arrive within [SecureHttpTimeouts.responseHead].
/// 7. For 301, 302, 303, 307 and 308 with a `Location`, the hop's
///    connection is destroyed unread and steps 2-6 run again for the target
///    (see "Redirects"). Otherwise the response is returned with its body
///    as a stream ([SecureHttpResponse.body]).
///
/// Nothing is shared between hops, requests or plugins: every hop has its
/// own connection and its own `HttpClient`, closed when the hop ends, so a
/// pinned connection is never reused for another host and no cookie is
/// stored here (the cookie jar of task 3.5 plugs in through [HopHooks]).
///
/// ## Redirects
///
/// At most [fetchMaxRedirects] are followed; the next redirect response
/// fails with [SecureHttpFailure.tooManyRedirects] (a loop ends there too).
/// The `Location` is resolved against the current URL and must pass the
/// same checks as a first URL; a target that is not `https`, not on the
/// allowlist, malformed or too long fails with
/// [SecureHttpFailure.domainNotAllowed] (the spec gives that reason for
/// every hop that fails the allowlist or HTTPS rule) and is never
/// resolved or contacted. Its addresses are then vetted afresh. 303 turns
/// any method but GET and HEAD into GET, 301 and 302 turn POST into GET
/// (the Fetch standard's rules); a request turned into GET loses its body
/// and its `Content-Type`, `Content-Encoding`, `Content-Language` and
/// `Content-Location`. 307 and 308 keep method and body. When the target's
/// host differs from the current hop's host, only the caller's headers in
/// [crossOriginHeaders] go along; every other one (`Authorization`,
/// `Cookie`, `X-Api-Key`, any custom name) is dropped for the rest of the
/// request, also if a later hop returns to the first host. A request body is
/// never sent to another host: a redirect that would repeat it there (307 and
/// 308, and 301 and 302 for methods other than POST) is not followed, and
/// its response is returned as it is, so the caller sees the 3xx status and
/// the `Location`. The target is still checked first, so one off the
/// allowlist fails as always. Port and scheme cannot differ (always https
/// and 443), so "another host" and "another origin" are the same thing here.
/// Statuses 300, 304, 305 and 306, and a redirect status without `Location`,
/// are returned as they are.
///
/// ## Body, limits and cancellation
///
/// The body stream counts bytes after decompression and fails with
/// [SecureHttpFailure.responseTooLarge] past the request's
/// `maxResponseBytes` (a declared `Content-Length` above it fails before
/// reading). Only gzip is asked for and decoded, fed to the decoder in
/// small slices so a decompression bomb cannot expand far beyond the limit
/// in memory; any other `Content-Encoding` fails with
/// [SecureHttpFailure.protocolError]. A gzip body must be exactly one
/// complete member whose trailer matches the CRC-32 and length of the
/// decoded bytes: a body cut short (anywhere, header included), without
/// its trailer, with a wrong trailer, with data after it, or of several
/// concatenated members fails with [SecureHttpFailure.protocolError]
/// ([_GzipBody] says precisely what is checked). An empty gzip body is
/// accepted only where no body is expected (HEAD, 204, 304) or
/// `Content-Length: 0` is declared. A non-gzip body shorter than its
/// `Content-Length`, or a chunked body without its last chunk, fails with
/// [SecureHttpFailure.protocolError] too (`dart:io` raises); a body
/// delimited only by the connection closing cannot be checked. A response
/// head larger than
/// [fetchMaxResponseHeaderBytes] fails with `response-too-large`. Each
/// phase has its own timeout ([SecureHttpTimeouts]); a body that stalls
/// for [SecureHttpTimeouts.idle] is aborted. The caller's `cancelled`
/// future (task 3.4 passes `HostCallCancellation.whenCancelled`) aborts
/// the request at any point (DNS, connect, handshake, head, body):
/// pending sockets are destroyed, including one that finishes connecting
/// after the abort. The overall 20 second deadline and the concurrency
/// limit are task 3.4's.
///
/// ## Proxies, VPNs
///
/// System or environment proxies are never used, so no proxy can resolve
/// names on the plugin's behalf. On a device with a VPN, DNS answers come
/// from the VPN's resolver and packets go through the tunnel; the address
/// checks still apply to whatever the resolver returns. Where a network
/// enforces an HTTP proxy (PAC or MDM proxy settings, which `dart:io` does
/// not read anyway), direct connections fail with `connect-failed` or
/// `timeout`.
///
/// ## Development hosts
///
/// Only in a build with `--dart-define=GOLPO_DEV_HOSTS=true` and only for
/// a client made with `developmentHosts: true` (the ones under
/// `host.fetch` and the package fetcher), steps 3 and 5 change for the fixed development names of
/// `dev_hosts.dart`: such a name may resolve to the one configured
/// non-public address, and its certificate is verified against the
/// development CA alone. Every other host, and every other step, is as
/// above. Without the define this code is unreachable and tree-shaken.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/net_io.dart';

import '../install/crc32.dart';
import '../policy.dart';
import '../runtime/host_bridge.dart';
import 'dev_hosts.dart';

/// Why a secure request failed: the error `code` and `reason` delivered to
/// plugin code, and a fixed message that never names an address.
enum SecureHttpFailure {
  /// The first URL is not `https` (spec reason).
  insecureScheme(
    'network',
    'insecure-scheme',
    'Only https URLs can be fetched',
  ),

  /// A URL or redirect target is not on the allowlist, or not acceptable
  /// at all (spec reason).
  domainNotAllowed(
    'network',
    'domain-not-allowed',
    'The URL is not on this plugin\'s network allowlist',
  ),

  /// The host name resolved to an address plugins may not reach (spec
  /// reason).
  addressNotAllowed(
    'network',
    'address-not-allowed',
    'The host name resolved to an address that is not allowed',
  ),

  /// The body (or the head) exceeded its limit (spec reason).
  responseTooLarge(
    'network',
    'response-too-large',
    'The response is larger than allowed',
  ),

  /// More than [fetchMaxRedirects] redirects.
  tooManyRedirects('network', 'too-many-redirects', 'Too many redirects'),

  /// DNS lookup failed or returned no address.
  dnsFailed('network', 'dns-failed', 'The host name could not be resolved'),

  /// No vetted address accepted a TCP connection.
  connectFailed('network', 'connect-failed', 'Could not connect to the host'),

  /// The TLS handshake or certificate verification failed.
  tlsFailed('network', 'tls-failed', 'The secure connection failed'),

  /// A phase took longer than allowed.
  timeout('network', 'timeout', 'The request timed out'),

  /// The connection broke or the server sent something that is not valid
  /// HTTP (including an unsupported content encoding or a bad gzip body).
  protocolError(
    'network',
    'protocol-error',
    'The server sent an invalid response',
  ),

  /// The caller aborted the request.
  aborted('network', 'aborted', 'The request was cancelled'),

  /// The method, headers or body cannot be sent.
  invalidRequest('plugin-fault', 'invalid-request', 'The request is not valid');

  const SecureHttpFailure(this.code, this.reason, this.message);

  /// The taxonomy code (plugin-host-api spec, "Error taxonomy").
  final String code;

  /// The reason token.
  final String reason;

  /// A fixed message, safe to show to plugin code.
  final String message;
}

/// A failed secure request.
final class SecureHttpException implements Exception {
  SecureHttpException(this.failure, [this.detail]);

  final SecureHttpFailure failure;

  /// Host-side diagnostic text for logs. Never delivered to plugin code: it
  /// may name addresses or headers.
  final String? detail;

  /// The error delivered to plugin code: code, reason and the fixed
  /// message only.
  HostCallError toHostCallError() =>
      HostCallError(failure.code, failure.message, reason: failure.reason);

  @override
  String toString() =>
      'SecureHttpException(${failure.code}/${failure.reason}'
      '${detail == null ? '' : ': $detail'})';
}

/// The `Cookie` header made of the caller's [existing] header followed by
/// the [extra] cookies of a hook, without any [extra] pair whose name the
/// caller already set (names compare exactly), so a name is never sent
/// twice. Pairs without `=` are kept as they are.
String joinCookieHeaders(String existing, String extra) {
  String nameOf(String pair) {
    final eq = pair.indexOf('=');
    return (eq < 0 ? pair : pair.substring(0, eq)).trim();
  }

  if (existing.trim().isEmpty) return extra;
  final taken = {
    for (final pair in existing.split(';'))
      if (pair.trim().isNotEmpty) nameOf(pair),
  };
  final added = [
    for (final pair in extra.split(';'))
      if (pair.trim().isNotEmpty && !taken.contains(nameOf(pair))) pair.trim(),
  ];
  return added.isEmpty ? existing : '$existing; ${added.join('; ')}';
}

/// Per-hop hooks for the cookie jar (task 3.5) and anything else that must
/// see every hop, redirects included.
abstract interface class HopHooks {
  /// Extra headers for the hop to [url] (for example the jar's `Cookie`).
  /// They are validated like caller headers and computed afresh for each
  /// hop, so they are not dropped on a host change. A `cookie` here is
  /// joined to a caller-set `Cookie` with `; `, minus any cookie whose name
  /// the caller already set (the caller's value wins, see
  /// [joinCookieHeaders]); any other name replaces the caller's value.
  FutureOr<Map<String, String>> headersFor(Uri url);

  /// The head of every response, redirects included, before the next hop
  /// starts (for example to store `Set-Cookie`).
  void onResponse(Uri url, int statusCode, Map<String, List<String>> headers);
}

/// The step a request has reached, as a [SecureHttpObserver] hears it.
enum SecureHttpPhase { checking, lookup, connect, tls, waiting, reading }

/// Watches one request for the plugin's activity log (log-plugin-requests
/// design D1). It only listens: nothing it does changes the request, the
/// client awaits none of it, and its methods must not throw.
abstract interface class SecureHttpObserver {
  /// A hop to the checked [url] starts with these [headers] (those of the
  /// hooks included) and this [body].
  void onHopStart(
    String method,
    Uri url,
    Map<String, String> headers,
    List<int>? body,
  );

  /// The current hop reached [phase].
  void onPhase(SecureHttpPhase phase);

  /// The head of the current hop's answer has arrived.
  void onHopResponse(int statusCode, Map<String, List<String>> headers);

  /// The answer redirects to [target], which is followed or refused next.
  /// The text of a refused target is the server's: any length, any content.
  void onRedirect(String target);

  /// The last hop's body is about to be read; [received] counts its bytes.
  void onBody(int Function() received);
}

/// Timeouts of one hop. Defaults come from the policy file.
final class SecureHttpTimeouts {
  const SecureHttpTimeouts({
    this.dns = fetchDnsTimeout,
    this.connect = fetchConnectTimeout,
    this.responseHead = fetchResponseHeadTimeout,
    this.idle = fetchIdleTimeout,
  });

  /// One DNS lookup.
  final Duration dns;

  /// TCP connect (all vetted addresses together) plus the TLS handshake.
  final Duration connect;

  /// From sending the request until the whole response head is in.
  final Duration responseHead;

  /// Longest gap between body chunks (and before the body is listened to).
  final Duration idle;
}

/// One request.
final class SecureHttpRequest {
  SecureHttpRequest(
    this.url, {
    this.method = 'GET',
    this.headers = const {},
    this.body,
    this.maxResponseBytes = fetchMaxResponseBytes,
    this.cancelled,
    this.hooks,
    this.observer,
    this.followRedirects = true,
  });

  /// The URL text as the plugin gave it.
  final String url;

  /// The method; case-insensitive for the standard ones.
  final String method;

  /// Caller headers. Names are case-insensitive and must be unique.
  final Map<String, String> headers;

  /// The request body, or null.
  final List<int>? body;

  /// The body limit, counted after decompression.
  final int maxResponseBytes;

  /// Completes when the request is no longer wanted; aborts it.
  final Future<void>? cancelled;

  /// Per-hop hooks, or null.
  final HopHooks? hooks;

  /// What writes the plugin's log entry for this request. Null only for the
  /// app's own requests (`request_log_guard_test.dart` lists them).
  final SecureHttpObserver? observer;

  /// Whether redirects are followed (the default). When false, a redirect
  /// response is returned as it is, so a caller with its own redirect rules
  /// (the package fetcher, design D14) can apply them and send each hop as
  /// a new request; every hop still gets all of the checks above.
  final bool followRedirects;
}

/// A response whose head has arrived. Its [body] must be read, or the
/// response [abort]ed; an unread body is aborted after
/// [SecureHttpTimeouts.idle].
final class SecureHttpResponse {
  SecureHttpResponse._({
    required this.statusCode,
    required this.reasonPhrase,
    required this.url,
    required this.redirectCount,
    required this.headers,
    required this._body,
  });

  final int statusCode;
  final String reasonPhrase;

  /// The final URL (after redirects), without fragment.
  final Uri url;

  /// How many redirects were followed.
  final int redirectCount;

  /// The response headers with lowercase names, as received (including
  /// `content-encoding` and `content-length` of a decoded body).
  final Map<String, List<String>> headers;

  final _Body _body;

  /// The body, decompressed. Single subscription. Fails with a
  /// [SecureHttpException].
  Stream<List<int>> get body => _body.stream;

  /// Body bytes delivered so far (after decompression).
  int get bytesReceived => _body.count;

  /// Reads the whole body.
  Future<Uint8List> readBytes() async {
    final out = BytesBuilder(copy: false);
    await for (final chunk in body) {
      out.add(chunk);
    }
    return out.takeBytes();
  }

  /// Aborts the response and closes its connection; the body stream, if
  /// listened to, fails with [SecureHttpFailure.aborted].
  void abort() =>
      _body.attempt.abort(SecureHttpException(SecureHttpFailure.aborted));
}

/// Headers the client sets or controls itself; a caller (or hook) setting
/// one is refused with [SecureHttpFailure.invalidRequest]. Task 3.4 strips
/// the plugin-facing forbidden headers before calling; this is the floor
/// that no caller header can get past, so none can change the connection
/// target, the framing or the transfer coding. Every name starting with
/// `proxy-` is refused too.
const Set<String> hostOwnedHeaders = {
  'accept-encoding',
  'connection',
  'content-length',
  'expect',
  'host',
  'http2-settings',
  'keep-alive',
  'te',
  'trailer',
  'transfer-encoding',
  'upgrade',
};

/// The only caller headers that follow a redirect to another host: what the
/// caller can read, who it says it is, the byte range and the conditions.
/// A list of what is safe, because nobody can list every name that carries a
/// key (`X-Api-Key`, `X-Auth-Token`, ...). The SDK's mock host has the same
/// list (`mock-fetch.ts`); the shared fetch-safety vectors hold both to it.
const Set<String> crossOriginHeaders = {
  'accept',
  'accept-language',
  'if-match',
  'if-modified-since',
  'if-none-match',
  'if-range',
  'if-unmodified-since',
  'range',
  'user-agent',
};

/// Methods a request may use. CONNECT and TRACE are not among them.
const Set<String> allowedMethods = {
  'DELETE',
  'GET',
  'HEAD',
  'OPTIONS',
  'PATCH',
  'POST',
  'PUT',
};

// not-a-limit: HTTP redirect statuses (RFC 9110)
const Set<int> _redirectStatuses = {301, 302, 303, 307, 308};

/// Headers describing a body, dropped when a redirect turns the request
/// into a GET.
const Set<String> _bodyHeaders = {
  'content-encoding',
  'content-language',
  'content-location',
  'content-type',
};

final _token = RegExp(r"^[!#$%&'*+\-.^_`|~0-9A-Za-z]+$");

/// Visible ASCII, space and tab: no CR, LF, NUL or other control, and no
/// obs-text (bytes above 0x7F, which `dart:io` refuses in part and peers
/// read differently); a plugin percent-encodes anything else.
final _headerValue = RegExp(r'^[\t\x20-\x7E]*$');

/// URL text that parsers disagree about (same rule as
/// [DomainAllowlist.allowsUrl]).
final _ambiguousUrlText = RegExp(r'[\\\s\x00-\x1F\x7F]');

// not-a-limit: the HTTPS port
const _httpsPort = 443;

/// A secure HTTP client for one plugin: every request it sends is limited
/// to [allowlist]. Holds no connection or state between requests.
final class SecureHttpClient {
  /// [trustedRootsForTesting] replaces the platform's trusted roots and
  /// exists for tests with a throwaway CA only; production code never
  /// passes it. Certificate errors can never be overridden either way.
  ///
  /// [developmentHosts] asks for the development-host rules of
  /// add-reference-plugins D9 (`services/dev_hosts.dart`); only the
  /// clients under `host.fetch` and the package fetcher ask, and they hold
  /// only for a host that [allowlist] names: `*` alone never reaches a
  /// development host or a private address. It has no effect at all unless the build
  /// defines `GOLPO_DEV_HOSTS` ([golpoDevHosts]), which no store or release
  /// target does. [developmentHostsForTesting] replaces the development
  /// defines in tests and is ignored in the same way.
  SecureHttpClient({
    required this.allowlist,
    this._resolver = const SystemHostResolver(),
    this._connector = const SystemPinnedConnector(),
    this._timeouts = const SecureHttpTimeouts(),
    SecurityContext? trustedRootsForTesting,
    bool developmentHosts = false,
    DevHostOverrides? developmentHostsForTesting,
  }) : _context = trustedRootsForTesting ?? _platformContext(),
       _dev = _devPolicy(developmentHosts, developmentHostsForTesting);

  /// The hosts this plugin may reach.
  final DomainAllowlist allowlist;

  final HostResolver _resolver;
  final PinnedConnector _connector;
  final SecureHttpTimeouts _timeouts;
  final SecurityContext _context;

  /// The development-host rules, or null: always null without
  /// [golpoDevHosts], so the development path is dead code there.
  final DevHostPolicy? _dev;

  static DevHostPolicy? _devPolicy(bool wanted, DevHostOverrides? overrides) {
    if (!golpoDevHosts) return null;
    if (!wanted) return null;
    return DevHostPolicy.forBuild(overrides);
  }

  static SecurityContext _platformContext() =>
      SecurityContext(withTrustedRoots: true)
        ..minimumTlsProtocolVersion = TlsProtocolVersion.tls1_2;

  /// Sends [request], following redirects, and completes with the final
  /// response once its head has arrived. Fails with a
  /// [SecureHttpException] only.
  Future<SecureHttpResponse> send(SecureHttpRequest request) async {
    final attempt = _Attempt();
    void cancel(Object? _) =>
        attempt.abort(SecureHttpException(SecureHttpFailure.aborted));
    final cancelled = request.cancelled;
    if (cancelled != null) unawaited(cancelled.then(cancel, onError: cancel));
    try {
      return await _send(request, attempt);
    } on Object catch (e) {
      final error = _asFailure(e, SecureHttpFailure.protocolError);
      attempt.abort(error);
      throw attempt.abortError ?? error;
    }
  }

  Future<SecureHttpResponse> _send(
    SecureHttpRequest request,
    _Attempt attempt,
  ) async {
    var method = _checkMethod(request.method);
    final headers = _checkHeaders(request.headers);
    List<int>? body = request.body;
    if (body != null && (method == 'GET' || method == 'HEAD')) {
      throw SecureHttpException(
        SecureHttpFailure.invalidRequest,
        'a $method request cannot have a body',
      );
    }
    var uri = _checkFirstUrl(request.url);
    var redirects = 0;
    final observer = request.observer;
    while (true) {
      final hopHeaders = {...headers};
      final hooks = request.hooks;
      if (hooks != null) {
        final extra = _checkHeaders(
          await attempt.guard(Future.value(hooks.headersFor(uri))),
          what: 'hook header',
        );
        for (final MapEntry(:key, :value) in extra.entries) {
          final existing = hopHeaders[key];
          hopHeaders[key] = key == 'cookie' && existing != null
              ? joinCookieHeaders(existing, value)
              : value;
        }
        _checkHeaderTotals(hopHeaders);
      }
      observer?.onHopStart(method, uri, hopHeaders, body);
      final hop = await _hop(attempt, uri, method, hopHeaders, body, observer);
      observer?.onHopResponse(hop.response.statusCode, hop.headers);
      hooks?.onResponse(uri, hop.response.statusCode, hop.headers);
      final status = hop.response.statusCode;
      final locations = hop.headers['location'];
      if (!_redirectStatuses.contains(status) ||
          locations == null ||
          !request.followRedirects) {
        return _finish(
          attempt,
          hop,
          uri,
          method,
          redirects,
          request.maxResponseBytes,
          observer,
        );
      }
      if (redirects == fetchMaxRedirects) {
        observer?.onRedirect(locations.first);
        throw SecureHttpException(SecureHttpFailure.tooManyRedirects);
      }
      if (locations.length != 1) {
        throw SecureHttpException(
          SecureHttpFailure.protocolError,
          'redirect with ${locations.length} Location headers',
        );
      }
      final Uri next;
      try {
        next = _checkRedirectTarget(uri, locations.single);
      } on SecureHttpException {
        observer?.onRedirect(_targetText(uri, locations.single));
        rethrow;
      }
      final crossOrigin = next.host != uri.host;
      // not-a-limit: HTTP redirect statuses that switch the method to GET
      if ((status == 303 && method != 'GET' && method != 'HEAD') ||
          // not-a-limit: HTTP statuses 301 and 302 switch POST to GET
          ((status == 301 || status == 302) && method == 'POST')) {
        method = 'GET';
        body = null;
        headers.removeWhere((name, _) => _bodyHeaders.contains(name));
      } else if (crossOrigin && body != null && body.isNotEmpty) {
        // Following it would hand the body to another host.
        return _finish(
          attempt,
          hop,
          uri,
          method,
          redirects,
          request.maxResponseBytes,
          observer,
        );
      }
      attempt.endHop();
      observer?.onRedirect('$next');
      redirects++;
      if (crossOrigin) {
        headers.removeWhere((name, _) => !crossOriginHeaders.contains(name));
      }
      uri = next;
    }
  }

  /// One hop: resolve, vet, connect, handshake, send, read the head.
  Future<_Hop> _hop(
    _Attempt attempt,
    Uri uri,
    String method,
    Map<String, String> headers,
    List<int>? body,
    SecureHttpObserver? observer,
  ) async {
    final host = uri.host;
    observer?.onPhase(SecureHttpPhase.lookup);
    final addresses = await _resolve(attempt, host);
    observer?.onPhase(SecureHttpPhase.connect);
    final connection = _connect(attempt, host, addresses, observer);
    await connection;
    observer?.onPhase(SecureHttpPhase.waiting);

    final client = HttpClient()
      ..findProxy = ((_) => 'DIRECT')
      ..autoUncompress = false
      ..userAgent = null
      ..maxConnectionsPerHost = 1;
    var handedOver = false;
    client.connectionFactory = (target, proxyHost, proxyPort) {
      if (handedOver ||
          proxyHost != null ||
          target.host != host ||
          target.port != _httpsPort) {
        return Future.error(
          StateError('connection factory asked for an unvetted connection'),
        );
      }
      handedOver = true;
      return Future.value(ConnectionTask.fromSocket(connection, () {}));
    };
    attempt.own(() => client.close(force: true));

    final HttpClientResponse response;
    try {
      final req = await attempt.guard(client.openUrl(method, uri));
      req
        ..followRedirects = false
        ..maxRedirects = 0
        ..persistentConnection = false;
      req.headers
        ..removeAll(HttpHeaders.acceptEncodingHeader)
        ..removeAll(HttpHeaders.userAgentHeader);
      for (final MapEntry(:key, :value) in headers.entries) {
        req.headers.set(key, value);
      }
      req.headers.set(HttpHeaders.acceptEncodingHeader, 'gzip');
      if (body != null) {
        req
          ..contentLength = body.length
          ..add(body);
      } else if (method != 'GET' && method != 'HEAD') {
        req.contentLength = 0;
      }
      response = await attempt.guard(req.close(), _timeouts.responseHead);
    } on Object catch (e) {
      throw _asFailure(e, SecureHttpFailure.protocolError);
    }

    final responseHeaders = <String, List<String>>{};
    var headBytes = 0;
    response.headers.forEach((name, values) {
      responseHeaders[name.toLowerCase()] = List.unmodifiable(values);
      for (final v in values) {
        headBytes += name.length + v.length;
      }
    });
    if (headBytes > fetchMaxResponseHeaderBytes) {
      throw SecureHttpException(
        SecureHttpFailure.responseTooLarge,
        'response head of $headBytes bytes',
      );
    }
    return _Hop(response, Map.unmodifiable(responseHeaders));
  }

  Future<List<InternetAddress>> _resolve(_Attempt attempt, String host) async {
    final List<InternetAddress> addresses;
    try {
      addresses = await attempt.guard(_resolver.lookup(host), _timeouts.dns);
    } on SecureHttpException {
      rethrow;
    } on Object catch (e) {
      throw SecureHttpException(SecureHttpFailure.dnsFailed, _describe(e));
    }
    if (addresses.isEmpty) {
      throw SecureHttpException(SecureHttpFailure.dnsFailed, 'no addresses');
    }
    for (final address in addresses) {
      final category = classifyAddress(address);
      if (!category.isPublic) {
        final dev = _dev;
        if (golpoDevHosts && dev != null) {
          if (_isNamedDevHost(dev, host)) {
            if (dev.exempts(host, address)) continue;
            throw SecureHttpException(
              SecureHttpFailure.addressNotAllowed,
              dev.refusal(host, category),
            );
          }
        }
        throw SecureHttpException(
          SecureHttpFailure.addressNotAllowed,
          '$host resolved to a ${category.name} address',
        );
      }
    }
    return addresses.take(fetchMaxResolvedAddresses).toList();
  }

  /// Connects to the first vetted address that accepts, then secures the
  /// socket for [host]. The whole step shares one timeout.
  Future<Socket> _connect(
    _Attempt attempt,
    String host,
    List<InternetAddress> addresses,
    SecureHttpObserver? observer,
  ) async {
    final budget = Stopwatch()..start();
    Duration remaining() {
      final left = _timeouts.connect - budget.elapsed;
      return left.isNegative ? Duration.zero : left;
    }

    RawSocket? raw;
    Object? lastError;
    for (final address in addresses) {
      try {
        final task = _connector.startConnect(address, _httpsPort);
        attempt.own(task.cancel);
        unawaited(task.socket.then(attempt.ownRaw, onError: _ignore));
        raw = await attempt.guard(task.socket, remaining());
        break;
      } on SecureHttpException {
        rethrow;
      } on Object catch (e) {
        lastError = e;
      }
    }
    if (raw == null) {
      throw SecureHttpException(
        SecureHttpFailure.connectFailed,
        _describe(lastError),
      );
    }
    observer?.onPhase(SecureHttpPhase.tls);
    final RawSecureSocket secure;
    try {
      // The handshake runs on [raw], which this attempt owns: closing it
      // ends the handshake however the server behaves.
      final handshake = RawSecureSocket.secure(
        raw,
        host: host,
        context: _contextFor(host),
        onBadCertificate: _neverTrust,
        supportedProtocols: const ['http/1.1'],
      );
      unawaited(handshake.then(attempt.ownRaw, onError: _ignore));
      secure = await attempt.guard(handshake, remaining());
    } on SecureHttpException {
      rethrow;
    } on Object catch (e) {
      throw SecureHttpException(SecureHttpFailure.tlsFailed, _describe(e));
    }
    final socket = Future.value(PinnedTlsSocket(secure));
    unawaited(socket.then(attempt.ownSocket));
    return socket;
  }

  /// Whether the development rules hold for [host]: a listed development
  /// name that the plugin's allowlist names, not one that only `*` covers.
  bool _isNamedDevHost(DevHostPolicy dev, String host) =>
      dev.lists(host) && allowlist.namesHost(host);

  /// The trust for [host]: the development CA alone for a named development
  /// host, the platform roots for every other host.
  SecurityContext _contextFor(String host) {
    final dev = _dev;
    if (golpoDevHosts && dev != null && _isNamedDevHost(dev, host)) {
      return dev.context;
    }
    return _context;
  }

  SecureHttpResponse _finish(
    _Attempt attempt,
    _Hop hop,
    Uri uri,
    String method,
    int redirects,
    int maxBytes,
    SecureHttpObserver? observer,
  ) {
    observer?.onPhase(SecureHttpPhase.reading);
    final response = hop.response;
    final encodings = [
      for (final v in hop.headers['content-encoding'] ?? const <String>[])
        for (final part in v.split(','))
          if (part.trim().isNotEmpty) part.trim().toLowerCase(),
    ]..removeWhere((e) => e == 'identity');
    final bool gzipped;
    // HEAD, 204 and 304 responses have no body whatever Content-Length says.
    final bodiless =
        method == 'HEAD' ||
        // not-a-limit: HTTP statuses without a body (RFC 9110)
        response.statusCode == 204 ||
        // not-a-limit: HTTP statuses without a body (RFC 9110)
        response.statusCode == 304;
    if (encodings.isEmpty) {
      gzipped = false;
      if (!bodiless && response.contentLength > maxBytes) {
        throw SecureHttpException(
          SecureHttpFailure.responseTooLarge,
          'declared length ${response.contentLength}',
        );
      }
    } else if (encodings.length == 1 &&
        (encodings.single == 'gzip' || encodings.single == 'x-gzip')) {
      // Zero bytes are not a gzip stream, but where the response has no
      // body or declares `Content-Length: 0` there is nothing to decode
      // (and nothing that could have been cut). Any other gzip body,
      // including an empty one of unknown length, must be a whole member.
      gzipped = !bodiless && response.contentLength != 0;
    } else {
      throw SecureHttpException(
        SecureHttpFailure.protocolError,
        'unsupported content encoding $encodings',
      );
    }
    final body = _Body(
      attempt,
      response,
      gzipped: gzipped,
      maxBytes: maxBytes,
      idle: _timeouts.idle,
    );
    observer?.onBody(() => body.count);
    return SecureHttpResponse._(
      statusCode: response.statusCode,
      reasonPhrase: response.reasonPhrase,
      url: uri,
      redirectCount: redirects,
      headers: hop.headers,
      body: body,
    );
  }

  Uri _checkFirstUrl(String url) {
    if (url.length > fetchMaxUrlLength || _ambiguousUrlText.hasMatch(url)) {
      throw SecureHttpException(SecureHttpFailure.domainNotAllowed, 'bad URL');
    }
    final uri = Uri.tryParse(url);
    if (uri == null) {
      throw SecureHttpException(SecureHttpFailure.domainNotAllowed, 'bad URL');
    }
    if (uri.scheme != 'https') {
      throw SecureHttpException(SecureHttpFailure.insecureScheme);
    }
    return _checked(uri);
  }

  Uri _checkRedirectTarget(Uri current, String location) {
    if (location.length > fetchMaxUrlLength ||
        _ambiguousUrlText.hasMatch(location)) {
      throw SecureHttpException(
        SecureHttpFailure.domainNotAllowed,
        'bad redirect target',
      );
    }
    final ref = Uri.tryParse(location);
    if (ref == null) {
      throw SecureHttpException(
        SecureHttpFailure.domainNotAllowed,
        'bad redirect target',
      );
    }
    final Uri target;
    try {
      target = current.resolveUri(ref);
    } on FormatException {
      throw SecureHttpException(
        SecureHttpFailure.domainNotAllowed,
        'bad redirect target',
      );
    }
    if (target.toString().length > fetchMaxUrlLength) {
      throw SecureHttpException(
        SecureHttpFailure.domainNotAllowed,
        'bad redirect target',
      );
    }
    return _checked(target);
  }

  Uri _checked(Uri uri) {
    final checked = allowlist.checkedUri(uri);
    if (checked == null) {
      throw SecureHttpException(
        SecureHttpFailure.domainNotAllowed,
        'not allowed: ${uri.scheme}://${uri.host}',
      );
    }
    return checked.removeFragment();
  }
}

bool _neverTrust(X509Certificate certificate) => false;

String _checkMethod(String method) {
  final upper = method.toUpperCase();
  if (!_token.hasMatch(method) || !allowedMethods.contains(upper)) {
    throw SecureHttpException(SecureHttpFailure.invalidRequest, 'method');
  }
  return upper;
}

/// [headers] with lowercase names and trimmed values, validated.
Map<String, String> _checkHeaders(
  Map<String, String> headers, {
  String what = 'header',
}) {
  final out = <String, String>{};
  for (final MapEntry(:key, :value) in headers.entries) {
    if (!_token.hasMatch(key)) {
      throw SecureHttpException(SecureHttpFailure.invalidRequest, '$what name');
    }
    final name = key.toLowerCase();
    if (hostOwnedHeaders.contains(name) || name.startsWith('proxy-')) {
      throw SecureHttpException(
        SecureHttpFailure.invalidRequest,
        '$what $name is set by the host',
      );
    }
    if (!_headerValue.hasMatch(value)) {
      throw SecureHttpException(
        SecureHttpFailure.invalidRequest,
        '$what $name value',
      );
    }
    if (out.containsKey(name)) {
      throw SecureHttpException(
        SecureHttpFailure.invalidRequest,
        '$what $name given twice',
      );
    }
    out[name] = value.trim();
  }
  _checkHeaderTotals(out);
  return out;
}

void _checkHeaderTotals(Map<String, String> headers) {
  var size = 0;
  for (final MapEntry(:key, :value) in headers.entries) {
    size += key.length + value.length;
  }
  if (headers.length > fetchMaxRequestHeaders ||
      size > fetchMaxRequestHeaderBytes) {
    throw SecureHttpException(
      SecureHttpFailure.invalidRequest,
      'too many or too large headers',
    );
  }
}

/// [error] as a [SecureHttpException]: unchanged if it is one, otherwise
/// classified by type, with [fallback] for socket and HTTP errors.
SecureHttpException _asFailure(Object error, SecureHttpFailure fallback) =>
    switch (error) {
      SecureHttpException() => error,
      TimeoutException() => SecureHttpException(SecureHttpFailure.timeout),
      TlsException() => SecureHttpException(
        SecureHttpFailure.tlsFailed,
        _describe(error),
      ),
      _ => SecureHttpException(fallback, _describe(error)),
    };

/// What went wrong below HTTP, in the words of the system and without the
/// address: `dart:io` puts the whole URL into an [HttpException]'s text and
/// the IP address into a [SocketException]'s.
String _describe(Object? error) => switch (error) {
  SocketException(:final message, :final osError) => _join(message, osError),
  TlsException(:final message, :final osError) => _join(message, osError),
  HttpException(:final message) => message,
  FormatException(:final message) => message,
  _ => '${error.runtimeType}',
};

String _join(String message, OSError? os) => [
  if (message.isNotEmpty) message,
  if (os != null && os.message.isNotEmpty) os.message,
].join(': ');

/// [location] resolved against [current] for the log, or as it came.
String _targetText(Uri current, String location) {
  if (location.length > fetchMaxUrlLength) return location;
  try {
    return '${current.resolve(location)}';
  } on FormatException {
    return location;
  }
}

void _ignore(Object _) {}

final class _Hop {
  _Hop(this.response, this.headers);

  final HttpClientResponse response;
  final Map<String, List<String>> headers;
}

/// The life of one request: the resources of its current hop, and its
/// abort. Aborting (caller cancel, timeout, failure, or the end of the
/// body) destroys every resource; [guard] makes any pending step fail with
/// the abort's error at once.
final class _Attempt {
  var _resources = <void Function()>[];
  final _listeners = <void Function(SecureHttpException)>[];
  SecureHttpException? _abortError;
  var _ended = false;

  bool get isAborted => _abortError != null || _ended;

  SecureHttpException? get abortError => _abortError;

  /// Registers a disposal for the current hop; runs it at once when the
  /// attempt is already over.
  void own(void Function() dispose) {
    if (isAborted) {
      _run(dispose);
    } else {
      _resources.add(dispose);
    }
  }

  /// Owns [socket] for the current hop: destroyed with the hop, or at once
  /// when the attempt is already over (a socket that connects, or finishes
  /// its handshake, after an abort is never left open).
  void ownSocket(Socket socket) => own(socket.destroy);

  /// [ownSocket] for a raw (or raw secure) socket.
  void ownRaw(RawSocket socket) => own(() => unawaited(socket.close()));

  /// Disposes of the current hop's resources (a redirect was received).
  void endHop() {
    final list = _resources;
    _resources = [];
    list.reversed.forEach(_run);
  }

  /// Ends the attempt with [error]: disposes of everything and fails every
  /// guarded step. Only the first call counts.
  void abort(SecureHttpException error) {
    if (isAborted) return;
    _abortError = error;
    endHop();
    for (final l in [..._listeners]) {
      l(error);
    }
    _listeners.clear();
  }

  /// Ends the attempt normally (the body was read or dropped).
  void end() {
    if (isAborted) return;
    _ended = true;
    endHop();
    _listeners.clear();
  }

  void Function() onAbort(void Function(SecureHttpException) listener) {
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }

  /// [work], failing with the abort's error as soon as the attempt is
  /// aborted, and aborting it with [SecureHttpFailure.timeout] when
  /// [timeout] passes first.
  Future<T> guard<T>(Future<T> work, [Duration? timeout]) {
    final error = _abortError;
    if (error != null || _ended) {
      work.ignore();
      return Future.error(
        error ?? SecureHttpException(SecureHttpFailure.aborted),
      );
    }
    final done = Completer<T>();
    Timer? timer;
    void Function()? unlisten;
    void settle() {
      timer?.cancel();
      unlisten?.call();
    }

    unlisten = onAbort((e) {
      if (done.isCompleted) return;
      settle();
      done.completeError(e);
    });
    if (timeout != null) {
      timer = Timer(timeout, () {
        abort(SecureHttpException(SecureHttpFailure.timeout));
      });
    }
    work.then(
      (value) {
        if (done.isCompleted) return;
        settle();
        done.complete(value);
      },
      onError: (Object e, StackTrace s) {
        if (done.isCompleted) return;
        settle();
        done.completeError(e, s);
      },
    );
    return done.future;
  }

  static void _run(void Function() dispose) {
    try {
      dispose();
    } on Object {
      // Disposal is best effort: a socket that is already gone throws.
    }
  }
}

/// The response body: counted, limited, decompressed and timed.
final class _Body {
  _Body(
    this.attempt,
    this._upstream, {
    required this._gzipped,
    required this._maxBytes,
    required this._idle,
  }) {
    _out = StreamController<List<int>>(
      onListen: _listen,
      onPause: _pause,
      onResume: _resume,
      onCancel: _cancel,
    );
    if (_gzipped) _decoder = _GzipBody(_deliver);
    attempt.onAbort(_fail);
    _armIdle();
  }

  final _Attempt attempt;
  final Stream<List<int>> _upstream;
  final bool _gzipped;
  final int _maxBytes;
  final Duration _idle;
  late final StreamController<List<int>> _out;
  StreamSubscription<List<int>>? _subscription;
  _GzipBody? _decoder;
  Timer? _idleTimer;
  var count = 0;
  var _closed = false;

  Stream<List<int>> get stream => _out.stream;

  void _armIdle() {
    _idleTimer?.cancel();
    if (_closed) return;
    _idleTimer = Timer(_idle, () {
      attempt.abort(
        SecureHttpException(SecureHttpFailure.timeout, 'idle body'),
      );
    });
  }

  void _listen() {
    final error = attempt.abortError;
    if (error != null) {
      _closed = true;
      _idleTimer?.cancel();
      _out
        ..addError(error)
        ..close();
      return;
    }
    if (attempt.isAborted) {
      // Ended without error before anyone listened: nothing to deliver.
      _out.close();
      return;
    }
    _armIdle();
    _subscription = _upstream.listen(
      _onData,
      onError: (Object e) {
        _fail(
          attempt.abortError ?? _asFailure(e, SecureHttpFailure.protocolError),
        );
      },
      onDone: _onDone,
      cancelOnError: true,
    );
  }

  void _pause() {
    _idleTimer?.cancel();
    _subscription?.pause();
  }

  void _resume() {
    _armIdle();
    _subscription?.resume();
  }

  Future<void> _cancel() async {
    _closed = true;
    _idleTimer?.cancel();
    final sub = _subscription;
    _subscription = null;
    attempt.end();
    await sub?.cancel().catchError((Object _) {});
  }

  void _onData(List<int> data) {
    if (_closed) return;
    _armIdle();
    try {
      if (_gzipped) {
        _decoder!.add(data, () => _closed);
      } else {
        _deliver(data);
      }
    } on SecureHttpException catch (e) {
      attempt.abort(e);
    } on Object catch (e) {
      attempt.abort(
        SecureHttpException(SecureHttpFailure.protocolError, _describe(e)),
      );
    }
  }

  void _deliver(List<int> chunk) {
    if (chunk.isEmpty) return;
    count += chunk.length;
    if (count > _maxBytes) {
      throw SecureHttpException(
        SecureHttpFailure.responseTooLarge,
        'more than $_maxBytes bytes',
      );
    }
    _out.add(chunk);
  }

  void _onDone() {
    if (_closed) return;
    try {
      _decoder?.close();
    } on SecureHttpException catch (e) {
      attempt.abort(e);
      return;
    } on Object catch (e) {
      attempt.abort(
        SecureHttpException(SecureHttpFailure.protocolError, _describe(e)),
      );
      return;
    }
    _closed = true;
    _idleTimer?.cancel();
    _subscription = null;
    attempt.end();
    _out.close();
  }

  /// Ends the body with [error]; delivered at once, or on listen when
  /// nobody listens yet.
  void _fail(SecureHttpException error) {
    if (_closed) return;
    _closed = true;
    _idleTimer?.cancel();
    final sub = _subscription;
    _subscription = null;
    sub?.cancel().catchError((Object _) {});
    if (_out.hasListener) {
      _out
        ..addError(error)
        ..close();
    }
  }
}

/// A `Content-Encoding: gzip` body (RFC 1952), decoded as it streams and
/// accepted only if it is one complete, intact gzip member. Every failure
/// is a [SecureHttpFailure.protocolError].
///
/// `dart:io`'s gzip decoder checks a member's CRC-32 and length (ISIZE)
/// when its trailer arrives, rejects bytes after a trailer that do not
/// start another member, and decodes concatenated members, but closing it
/// raises nothing when the input ends early: inside the header, inside the
/// deflate data, or before or inside the trailer. Neither it nor
/// [RawZLibFilter] (raw or not) tells where the deflate stream ended or
/// whether it did, and a raw filter ignores whatever follows the end. So
/// this class adds two checks of its own around that decoder:
///
/// * The first member's header is parsed here ([_GzipHeader]): magic,
///   method 8, no reserved flag; FEXTRA, FNAME and FCOMMENT are skipped
///   and FHCRC is verified; the whole header is bounded by
///   [fetchMaxGzipHeaderBytes]. A body that ends inside it fails.
/// * At the end, the last 8 bytes of the body must be the CRC-32 and the
///   length modulo 2^32 of everything decoded, computed here over the
///   output as it is delivered.
///
/// What that detects: a body cut anywhere (in the header always; in the
/// deflate data or the trailer, unless the last 8 bytes received happen to
/// equal the CRC-32 and the exact length of the output decoded so far,
/// about 2^-64 for a cut at a random place); a missing trailer; a wrong
/// CRC-32 or ISIZE (also caught by the decoder); trailing bytes (the
/// decoder rejects ones that cannot start a member; any others leave the
/// last 8 bytes describing something else). Concatenated members are
/// refused: the decoder verifies each member's trailer, the last of which
/// describes the last member only, so the check above fails unless every
/// earlier member decodes to nothing (then the output would be exactly the
/// verified last member and nothing lost; `dart:io`'s decoder refuses an
/// empty member followed by another on macOS and delivers the last member on
/// Linux, both safe). Members after the first get
/// their headers checked by zlib, which skips optional fields without
/// storing them.
///
/// Output is delivered while decoding (the body is never buffered), so a
/// stream listener may see chunks before the failure; `host.fetch` reads
/// the whole body first and delivers only the error. Input is fed in
/// [fetchGzipInputSliceBytes] byte slices and every output chunk is
/// counted against the limit as it is produced, so a decompression bomb
/// stops near the limit.
final class _GzipBody {
  _GzipBody(this._deliver) {
    _decoder = gzip.decoder.startChunkedConversion(_GzipOutput(this));
  }

  /// Delivers and counts decoded bytes; throws past the limit.
  final void Function(List<int>) _deliver;
  late final ByteConversionSink _decoder;
  final _header = _GzipHeader();
  final _crc = Crc32();
  var _length = 0;

  /// The last (up to) 8 body bytes received.
  final _tail = Uint8List(_gzipTrailerBytes);
  var _tailLength = 0;

  /// Feeds [data]; stops between slices once [stopped] returns true.
  void add(List<int> data, bool Function() stopped) {
    _header.add(data);
    _keepTail(data);
    for (
      var i = 0;
      i < data.length && !stopped();
      i += fetchGzipInputSliceBytes
    ) {
      final end = i + fetchGzipInputSliceBytes < data.length
          ? i + fetchGzipInputSliceBytes
          : data.length;
      _decoder.addSlice(data, i, end, false);
    }
  }

  void _output(List<int> chunk) {
    if (chunk.isEmpty) return;
    _crc.add(chunk);
    _length += chunk.length;
    _deliver(chunk);
  }

  void _keepTail(List<int> data) {
    final n = data.length;
    if (n >= _gzipTrailerBytes) {
      _tail.setRange(0, _gzipTrailerBytes, data, n - _gzipTrailerBytes);
      _tailLength = _gzipTrailerBytes;
      return;
    }
    final kept = _tailLength + n > _gzipTrailerBytes
        ? _gzipTrailerBytes - n
        : _tailLength;
    _tail
      ..setRange(0, kept, _tail, _tailLength - kept)
      ..setRange(kept, kept + n, data);
    _tailLength = kept + n;
  }

  int _tailWord(int at) =>
      _tail[at] |
      _tail[at + 1] << 8 |
      _tail[at + 2] << 16 |
      _tail[at + 3] << 24;

  /// The body ended: fails unless it was one whole, intact member.
  void close() {
    _decoder.close();
    if (!_header.complete) {
      throw SecureHttpException(
        SecureHttpFailure.protocolError,
        'gzip body ends inside its header',
      );
    }
    if (_tailLength < _gzipTrailerBytes ||
        _tailWord(0) != _crc.value ||
        _tailWord(4) != _length & 0xFFFFFFFF) {
      throw SecureHttpException(
        SecureHttpFailure.protocolError,
        'gzip body is cut short, lacks its trailer, has data after it or '
        'is more than one member',
      );
    }
  }
}

/// Receives decoded gzip output for a [_GzipBody].
final class _GzipOutput implements Sink<List<int>> {
  _GzipOutput(this._body);

  final _GzipBody _body;

  @override
  void add(List<int> data) => _body._output(data);

  @override
  void close() {}
}

const _gzipTrailerBytes = 8;

/// The parts of a gzip member header (RFC 1952 section 2.3) in order, with
/// the flag that makes an optional part present.
enum _GzipHeaderPart {
  fixed(0),
  extraLength(0x04),
  extra(0),
  name(0x08),
  comment(0x10),
  headerCrc(0x02),
  done(0);

  const _GzipHeaderPart(this.flag);

  final int flag;
}

/// Checks the first gzip member header as it arrives, byte by byte, and
/// keeps nothing of it but a running CRC and a few counters. FTEXT, MTIME,
/// XFL and OS are ignored; FEXTRA, FNAME and FCOMMENT are skipped; FHCRC is
/// compared with the low 16 bits of the CRC-32 of the header bytes before
/// it. Reserved flags, another magic or method, and a header longer than
/// [fetchMaxGzipHeaderBytes] fail.
final class _GzipHeader {
  var _part = _GzipHeaderPart.fixed;
  var _flags = 0;
  var _size = 0;
  final _crc = Crc32();

  /// Bytes of the current fixed-size field (the 10 fixed bytes, XLEN or
  /// the header CRC).
  final _field = Uint8List(10);
  var _fieldLength = 0;

  /// FEXTRA bytes still to skip.
  var _extraLeft = 0;

  bool get complete => _part == _GzipHeaderPart.done;

  void add(List<int> data) {
    for (var i = 0; i < data.length && !complete; i++) {
      _byte(data, i);
    }
  }

  void _byte(List<int> data, int at) {
    if (++_size > fetchMaxGzipHeaderBytes) {
      throw _bad('gzip header longer than $fetchMaxGzipHeaderBytes bytes');
    }
    final b = data[at];
    final part = _part;
    switch (part) {
      case _GzipHeaderPart.fixed:
        if (_collect(b, 10)) {
          if (_field[0] != 0x1f || _field[1] != 0x8b) throw _bad('not gzip');
          if (_field[2] != 8) throw _bad('gzip method ${_field[2]}');
          _flags = _field[3];
          if (_flags & 0xE0 != 0) throw _bad('reserved gzip header flags');
          _advance();
        }
      case _GzipHeaderPart.extraLength:
        if (_collect(b, 2)) {
          _extraLeft = _field[0] | _field[1] << 8;
          if (_extraLeft > 0) {
            _part = _GzipHeaderPart.extra;
          } else {
            _advance();
          }
        }
      case _GzipHeaderPart.extra:
        if (--_extraLeft == 0) _advance();
      case _GzipHeaderPart.name || _GzipHeaderPart.comment:
        if (b == 0) _advance();
      case _GzipHeaderPart.headerCrc:
        if (_collect(b, 2)) {
          if ((_field[0] | _field[1] << 8) != _crc.value & 0xFFFF) {
            throw _bad('gzip header CRC mismatch');
          }
          _advance();
        }
      case _GzipHeaderPart.done:
        return;
    }
    if (part != _GzipHeaderPart.headerCrc) _crc.add(data, at, at + 1);
  }

  /// Adds [b] to the current field; true (and the field reset for the next
  /// one) once it holds [length] bytes, which stay readable in [_field].
  bool _collect(int b, int length) {
    _field[_fieldLength++] = b;
    if (_fieldLength < length) return false;
    _fieldLength = 0;
    return true;
  }

  /// Moves to the next part the flags make present.
  void _advance() {
    for (final next in _GzipHeaderPart.values.skip(_part.index + 1)) {
      if (next == _GzipHeaderPart.done || _flags & next.flag != 0) {
        _part = next;
        return;
      }
    }
  }

  static SecureHttpException _bad(String detail) =>
      SecureHttpException(SecureHttpFailure.protocolError, detail);
}
