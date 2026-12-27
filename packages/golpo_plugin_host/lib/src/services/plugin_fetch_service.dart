/// `host.fetch` (task 3.4 of add-plugin-runtime; plugin-host-api spec,
/// "Allowlisted fetch", "Plugin-set User-Agent" and "Fetch limits and
/// isolation"; design D5), built on the [SecureHttpClient], which owns every
/// network safety rule (allowlist, HTTPS, address vetting, pinned TLS,
/// redirects, the body cap). This file maps the plugin-facing call to and
/// from it and adds what the client leaves to its caller.
///
/// ## Call shape
///
/// `host.fetch(url, options?)`, with `options` an object holding only
/// `method` (default `GET`; one of [allowedMethods], any case), `headers`
/// (an object of string values), `body` and `responseType` (`text` default,
/// `json` or `bytes`). The arguments are hostile data: any other option
/// name, a wrong type, more than two arguments or a duplicate header name
/// (names are case-insensitive) fails with `plugin-fault` reason
/// `invalid-request`; unknown options are refused rather than ignored, so a
/// typo such as `header` never silently drops a credential.
///
/// `body` is a string (sent as UTF-8) or `{ "base64": "..." }` for binary
/// data: the bridge carries JSON only, so there is no byte array type.
///
/// It resolves to `{ status, headers, url, body }`:
///
/// * `status`: the HTTP status, whatever it is. 3xx that were not followed
///   (no `Location`, 300, 304), 4xx and 5xx are returned, never thrown: they
///   are the server's answer. Only failures to obtain an answer reject.
/// * `headers`: an object of lower-case names; repeated headers are joined
///   with `, ` (as `Headers.get` of the Fetch standard). `Set-Cookie` and
///   `Set-Cookie2` are never exposed: cookies belong to the plugin's jar
///   (task 3.5), not to plugin code.
/// * `url`: the final URL after redirects, without fragment.
/// * `body`: `text` decodes with the `charset` of `Content-Type` when it is
///   ISO-8859-1 or US-ASCII, otherwise as UTF-8, replacing malformed
///   sequences with U+FFFD and dropping a leading byte order mark; `json` is
///   the parsed value (strict UTF-8 and strict JSON; an empty body of a
///   HEAD request or a 204, 205 or 304 response is `null`; anything else
///   invalid is `network` reason `invalid-json`); `bytes` is the standard
///   base64 text of the body.
///
/// ## Limits
///
/// * 10 MB response ([fetchMaxResponseBytes]), enforced by the client on
///   the streamed and the declared size.
/// * 20 seconds overall ([fetchDeadline]): one timer from the start of the
///   call that covers waiting for a slot, every redirect and the whole body.
///   Expiry aborts the request through the client's cancellation and rejects
///   with `network` reason `timeout`.
/// * 6 requests in flight per plugin ([fetchMaxConcurrent]): this service
///   is per plugin, so the limit is too. A further request waits in order
///   for a slot (its wait counts against its 20 seconds); a request that is
///   cancelled or times out while waiting leaves the queue, and a slot is
///   released on every way a request ends.
/// * The bridge carries at most [maxPluginValueBytes] (2 MiB) of JSON per
///   value and [maxPluginValueDepth] levels / [maxPluginValueItems] array
///   items, so a response that cannot cross the bridge is refused with
///   `network` reason `response-too-large` instead of reaching the shim as
///   an output-limit fault. [resultLimitBytes] defaults to that limit, so by
///   default the effective cap is 2 MiB, below the spec's 10 MB: the
///   transport for larger bodies does not exist yet. Pass null to apply
///   only the spec's cap (tests do).
///
/// ## Isolates
///
/// Decoding and encoding a body over [hostInlineWorkChars] happens in another
/// isolate ([runOffUi]): a request body before the request reaches this
/// service ([prepareFetchArguments]), a response body in
/// [PluginFetchService.fetchForBridge]. Every check stays here.
///
/// ## Headers
///
/// Caller headers the client owns, hop-by-hop headers and every `Proxy-*`
/// header are dropped silently ([stripPluginHeaders]); everything else is
/// the plugin's. `Cookie` set by the plugin is allowed: every request goes to
/// an allowlisted host, and on a redirect to another host the client keeps
/// only the names in [crossOriginHeaders]. A plugin `User-Agent` of 1 to [fetchMaxUserAgentChars]
/// printable ASCII characters is sent unchanged, any other (or none) is
/// replaced by `Golpo/<app version> (plugin <plugin id>)`. `Authorization`
/// and `Cookie` values are registered with the [SecretRegistry] so logs
/// never show them.
///
/// ## Activity log
///
/// Every call leaves one entry per hop in the plugin's log
/// (`logging/request_log.dart`), refused calls included. Writing it changes
/// neither the result, the error nor when they arrive.
///
/// ## Offline
///
/// The [ConnectivityProbe] is asked first, before any slot, DNS lookup or
/// connection; a device without connectivity rejects with `network` reason
/// `offline`. A probe that throws counts as online.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import '../logging/request_log.dart';
import '../logging/secret_registry.dart';
import '../policy.dart';
import '../runtime/host_bridge.dart';
import '../runtime/host_work.dart';
import 'secure_http_client.dart';

/// Whether the device has a network connection. The app supplies the real
/// adapter; this package is pure Dart.
abstract interface class ConnectivityProbe {
  /// Completes with false when there is no connectivity at all.
  Future<bool> isOnline();
}

/// A [ConnectivityProbe] that always reports a connection.
final class AlwaysOnline implements ConnectivityProbe {
  const AlwaysOnline();

  @override
  Future<bool> isOnline() async => true;
}

/// The headers of [headers] a plugin may send: [hostOwnedHeaders] and every
/// `Proxy-*` header removed. Names compare case-insensitively.
Map<String, String> stripPluginHeaders(Map<String, String> headers) => {
  for (final e in headers.entries)
    if (!hostOwnedHeaders.contains(e.key.toLowerCase()) &&
        !e.key.toLowerCase().startsWith('proxy-'))
      e.key: e.value,
};

/// The default `User-Agent` of [pluginId] under app [appVersion].
String defaultUserAgent(String appVersion, String pluginId) =>
    'Golpo/$appVersion (plugin $pluginId)';

/// The `host.fetch` of one plugin.
final class PluginFetchService {
  PluginFetchService({
    required this.pluginId,
    required this.client,
    required this.appVersion,
    this.connectivity = const AlwaysOnline(),
    this.secrets,
    this.hooks,
    this.requests,
    this.deadline = fetchDeadline,
    this.maxConcurrent = fetchMaxConcurrent,
    this.resultLimitBytes = maxPluginValueBytes,
  });

  /// The verified manifest id (from the host, never from plugin code).
  final String pluginId;

  /// The client for this plugin's allowlist.
  final SecureHttpClient client;

  /// The app version in the default User-Agent.
  final String appVersion;

  final ConnectivityProbe connectivity;

  /// Where `Authorization` and `Cookie` values are registered.
  final SecretRegistry? secrets;

  /// Per-hop hooks passed to every request (the cookie jar, task 3.5).
  final HopHooks? hooks;

  /// Where the entries of the requests go.
  final PluginRequestLog? requests;

  /// The overall deadline of a request.
  final Duration deadline;

  /// Requests in flight at once.
  final int maxConcurrent;

  /// The largest JSON result accepted, or null for none (see the library
  /// comment).
  final int? resultLimitBytes;

  var _inFlight = 0;
  final _waiters = Queue<Completer<void>>();

  /// Requests currently holding a slot.
  int get inFlight => _inFlight;

  /// Requests waiting for a slot.
  int get waiting => _waiters.length;

  /// The router handler: `fetch` of a [HostRequest].
  Future<Object?> handle(HostRequest request) =>
      fetchForBridge(request.args, request.cancellation, origin: request);

  /// Like [fetch], but a large result comes as an [EncodedHostResult] made
  /// in another isolate. [origin] is the request it answers, for the log.
  Future<Object?> fetchForBridge(
    List<Object?> args,
    HostCallCancellation cancellation, {
    HostRequest? origin,
  }) => _fetch(
    args,
    cancellation,
    origin,
    (answer) => answer.bytes.length <= hostInlineWorkChars
        ? answer.result()
        : runOffUi(
            pluginId,
            _encodedResult(answer),
            cancellation: cancellation,
          ),
  );

  /// Performs one `host.fetch` with the call's [args]; fails with a
  /// [HostCallError] only (anything else is a host bug and surfaces as one
  /// to the router).
  Future<Map<String, Object?>> fetch(
    List<Object?> args,
    HostCallCancellation cancellation,
  ) => _fetch(args, cancellation, null, (answer) => answer.result());

  Future<R> _fetch<R>(
    List<Object?> args,
    HostCallCancellation cancellation,
    HostRequest? origin,
    FutureOr<R> Function(_Answer) finish,
  ) async {
    final url = args.isEmpty ? null : args.first;
    final trace = requests?.begin(
      pluginId: pluginId,
      purpose: RequestPurpose.fetch,
      url: url is String ? url : '',
      callId: origin?.callId,
      entryPoint: origin?.entryPoint,
      allowlist: client.allowlist,
    );
    final _Parsed parsed;
    try {
      parsed = _parse(args);
    } on HostCallError catch (e) {
      trace?.refused(e.reason ?? e.code, e.message);
      rethrow;
    }
    trace?.asks(parsed.method);
    final call = _Call();
    final timer = Timer(deadline, () {
      call.timedOut = true;
      call.stop();
    });
    unawaited(cancellation.whenCancelled.then((_) => call.stop()));
    var slot = false;
    try {
      if (!await _online(call)) {
        throw const HostCallError(
          'network',
          'The device has no connection',
          reason: 'offline',
        );
      }
      await _acquire(call);
      slot = true;
      final response = await client.send(
        SecureHttpRequest(
          parsed.url,
          method: parsed.method,
          headers: parsed.headers,
          body: parsed.body,
          maxResponseBytes: _bodyLimit(),
          cancelled: call.stopped.future,
          hooks: hooks,
          observer: trace,
        ),
      );
      final bytes = await response.readBytes();
      trace?.bodyRead(bytes);
      final result = await finish(
        _Answer(
          method: parsed.method,
          responseType: parsed.responseType,
          statusCode: response.statusCode,
          headers: response.headers,
          url: '${response.url}',
          bytes: bytes,
          limit: resultLimitBytes,
        ),
      );
      trace?.answered();
      return result;
    } on SecureHttpException catch (e) {
      trace?.failed(e, deadline: call.timedOut ? deadline : null);
      throw _map(e, call);
    } on HostCallError catch (e) {
      if (slot) {
        trace?.unusable(
          e.reason ?? e.code,
          e.message,
          tooLarge: e.reason == SecureHttpFailure.responseTooLarge.reason,
        );
      } else if (call.isStopped) {
        trace?.endedInQueue(deadline: call.timedOut ? deadline : null);
      } else {
        trace?.refused(e.reason ?? e.code, e.message);
      }
      rethrow;
    } on Object {
      trace?.unusable('host-error', 'Golpo could not finish the request');
      rethrow;
    } finally {
      timer.cancel();
      if (slot) _release();
    }
  }

  int _bodyLimit() {
    final limit = resultLimitBytes;
    return limit == null || limit > fetchMaxResponseBytes
        ? fetchMaxResponseBytes
        : limit;
  }

  Future<bool> _online(_Call call) async {
    try {
      return await Future.any([
        connectivity.isOnline(),
        call.stopped.future.then((_) => true),
      ]);
    } on Object {
      return true;
    }
  }

  Future<void> _acquire(_Call call) async {
    if (call.isStopped) throw call.error();
    if (_inFlight < maxConcurrent && _waiters.isEmpty) {
      _inFlight++;
      return;
    }
    final waiter = Completer<void>();
    _waiters.add(waiter);
    unawaited(
      call.stopped.future.then((_) {
        if (_waiters.remove(waiter)) waiter.completeError(call.error());
      }),
    );
    await waiter.future;
  }

  void _release() {
    if (_waiters.isNotEmpty) {
      _waiters.removeFirst().complete(); // the slot passes on
    } else {
      _inFlight--;
    }
  }

  HostCallError _map(SecureHttpException e, _Call call) =>
      e.failure == SecureHttpFailure.aborted && call.timedOut
      ? call.error()
      : e.toHostCallError();

  _Parsed _parse(List<Object?> args) {
    Never invalid(String why) => throw HostCallError(
      'plugin-fault',
      'host.fetch: $why',
      reason: 'invalid-request',
    );
    if (args.isEmpty || args.length > 2) {
      invalid('expected a URL and optional options');
    }
    final url = args[0];
    if (url is! String) invalid('the URL must be a string');
    final rawOptions = args.length == 2 ? args[1] : null;
    if (rawOptions != null && rawOptions is! Map<String, Object?>) {
      invalid('options must be an object');
    }
    final options = (rawOptions as Map<String, Object?>?) ?? const {};
    for (final key in options.keys) {
      if (!const {'method', 'headers', 'body', 'responseType'}.contains(key)) {
        invalid('unknown option');
      }
    }

    final rawMethod = options['method'];
    if (rawMethod != null && rawMethod is! String) {
      invalid('method must be a string');
    }
    final method = ((rawMethod as String?) ?? 'GET').toUpperCase();
    if (!allowedMethods.contains(method)) invalid('unsupported method');

    final rawHeaders = options['headers'];
    if (rawHeaders != null && rawHeaders is! Map<String, Object?>) {
      invalid('headers must be an object');
    }
    if ((rawHeaders as Map<String, Object?>?) case final h?
        when h.length > fetchMaxRequestHeaders) {
      invalid('too many headers');
    }
    final given = <String, String>{};
    final seen = <String>{};
    final rawEntries =
        rawHeaders?.entries ?? const <MapEntry<String, Object?>>[];
    for (final e in rawEntries) {
      final value = e.value;
      if (value is! String) invalid('header values must be strings');
      if (!seen.add(e.key.toLowerCase())) invalid('duplicate header name');
      given[e.key] = value;
    }
    _registerSecrets(given);
    final headers = <String, String>{};
    String? userAgent;
    for (final e in stripPluginHeaders(given).entries) {
      if (e.key.toLowerCase() == 'user-agent') {
        userAgent = e.value;
      } else {
        headers[e.key] = e.value;
      }
    }
    headers['User-Agent'] = userAgent != null && _validUserAgent(userAgent)
        ? userAgent
        : defaultUserAgent(appVersion, pluginId);

    final rawBody = options['body'];
    List<int>? body;
    if (rawBody != null) {
      final encoded = rawBody is EncodedBody ? rawBody : EncodedBody(rawBody);
      body = encoded.bytes;
      if (body == null) invalid(encoded.error!);
    }

    final responseType = options['responseType'] ?? 'text';
    if (responseType is! String ||
        !const {'text', 'json', 'bytes'}.contains(responseType)) {
      invalid('responseType must be "text", "json" or "bytes"');
    }
    return _Parsed(url, method, headers, body, responseType);
  }

  static bool _validUserAgent(String value) =>
      value.isNotEmpty &&
      value.length <= fetchMaxUserAgentChars &&
      value.codeUnits.every((c) => c >= 0x20 && c <= 0x7E);

  void _registerSecrets(Map<String, String> headers) {
    final registry = secrets;
    if (registry == null) return;
    for (final e in headers.entries) {
      final name = e.key.toLowerCase();
      if (name == 'authorization' || name == 'proxy-authorization') {
        registry.add(pluginId, e.value);
        final space = e.value.indexOf(' ');
        if (space > 0) registry.add(pluginId, e.value.substring(space + 1));
      } else if (name == 'cookie') {
        registry.add(pluginId, e.value);
        for (final pair in _lastPairs(e.value)) {
          final eq = pair.indexOf('=');
          if (eq > 0) registry.add(pluginId, pair.substring(eq + 1).trim());
        }
      }
    }
  }
}

// Top-level: the closure sent to the isolate captures only [answer].
EncodedHostResult Function() _encodedResult(_Answer answer) =>
    () => EncodedHostResult(answer.result());

/// The last pairs of a `Cookie` header, in order: as many as the registry
/// keeps, so a header of a million pairs costs no more than that.
List<String> _lastPairs(String cookie) {
  final pairs = <String>[];
  var end = cookie.length;
  while (pairs.length < maxRedactedSecretsPerPlugin) {
    final semicolon = end == 0 ? -1 : cookie.lastIndexOf(';', end - 1);
    pairs.add(cookie.substring(semicolon + 1, end));
    if (semicolon < 0) break;
    end = semicolon;
  }
  return pairs.reversed.toList();
}

/// The arguments of `fetch` with the request body already encoded.
List<Object?> prepareFetchArguments(List<Object?> args) {
  if (args.length != 2) return args;
  final options = args[1];
  if (options is! Map<String, Object?> || options['body'] == null) return args;
  return [
    args[0],
    {...options, 'body': EncodedBody(options['body'])},
  ];
}

/// A request body as bytes, or why it is refused. Plugin data is plain JSON,
/// so a plugin cannot pass one itself.
final class EncodedBody {
  factory EncodedBody(Object? body) {
    if (body is String) return EncodedBody._(utf8.encode(body), null);
    if (body is! Map<String, Object?>) {
      return const EncodedBody._(
        null,
        'body must be a string or {"base64": "..."}',
      );
    }
    final b64 = body['base64'];
    if (body.length != 1 || b64 is! String) {
      return const EncodedBody._(
        null,
        'a body object must be exactly {"base64": "..."}',
      );
    }
    try {
      return EncodedBody._(base64.decode(b64), null);
    } on FormatException {
      return const EncodedBody._(null, 'the body is not valid base64');
    }
  }

  const EncodedBody._(this.bytes, this.error);

  final Uint8List? bytes;
  final String? error;
}

/// What a request got, as plain data that another isolate can turn into the
/// result.
final class _Answer {
  const _Answer({
    required this.method,
    required this.responseType,
    required this.statusCode,
    required this.headers,
    required this.url,
    required this.bytes,
    required this.limit,
  });

  final String method;
  final String responseType;
  final int statusCode;
  final Map<String, List<String>> headers;
  final String url;
  final Uint8List bytes;

  /// The largest JSON result accepted, or null for none.
  final int? limit;

  /// The value `host.fetch` resolves to.
  Map<String, Object?> result() {
    final headers = <String, String>{};
    for (final e in this.headers.entries) {
      final name = e.key.toLowerCase();
      if (name == 'set-cookie' || name == 'set-cookie2') continue;
      headers[name] = e.value.join(', ');
    }
    final noBody =
        method == 'HEAD' ||
        // not-a-limit: HTTP statuses without a body (RFC 9110)
        const {204, 205, 304}.contains(statusCode);
    final result = <String, Object?>{
      'status': statusCode,
      'headers': headers,
      'url': url,
      'body': switch (responseType) {
        'bytes' => base64.encode(bytes),
        'json' => _json(bytes, noBody),
        _ => _text(bytes, headers['content-type']),
      },
    };
    final limit = this.limit;
    if (limit != null && utf8.encode(jsonEncode(result)).length > limit) {
      throw _tooLarge();
    }
    return result;
  }

  static HostCallError _tooLarge() => HostCallError(
    SecureHttpFailure.responseTooLarge.code,
    SecureHttpFailure.responseTooLarge.message,
    reason: SecureHttpFailure.responseTooLarge.reason,
  );

  static String _text(Uint8List bytes, String? contentType) {
    final charset = RegExp(
      r'charset\s*=\s*"?([^";\s]+)',
      caseSensitive: false,
    ).firstMatch(contentType ?? '')?.group(1)?.toLowerCase();
    if (charset == 'iso-8859-1' ||
        charset == 'latin1' ||
        charset == 'us-ascii') {
      return latin1.decode(bytes);
    }
    final text = utf8.decode(bytes, allowMalformed: true);
    return text.startsWith('﻿') ? text.substring(1) : text;
  }

  static Object? _json(Uint8List bytes, bool noBody) {
    if (bytes.isEmpty && noBody) return null;
    final Object? value;
    try {
      value = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw const HostCallError(
        'network',
        'The response is not valid JSON',
        reason: 'invalid-json',
      );
    }
    // Iterative: a hostile body must not recurse the Dart stack. The body
    // sits one level inside the result object.
    var items = 0;
    final stack = <(Object?, int)>[(value, 2)];
    while (stack.isNotEmpty) {
      final (v, depth) = stack.removeLast();
      if (v is List<Object?>) {
        items += v.length;
        if (depth > maxPluginValueDepth || items > maxPluginValueItems) {
          throw _tooLarge();
        }
        for (final e in v) {
          stack.add((e, depth + 1));
        }
      } else if (v is Map<String, Object?>) {
        if (depth > maxPluginValueDepth) throw _tooLarge();
        for (final e in v.values) {
          stack.add((e, depth + 1));
        }
      }
    }
    return value;
  }
}

final class _Parsed {
  _Parsed(this.url, this.method, this.headers, this.body, this.responseType);

  final String url;
  final String method;
  final Map<String, String> headers;
  final List<int>? body;
  final String responseType;
}

/// The stop signal of one request: its deadline passed or the plugin call
/// no longer wants it.
final class _Call {
  final stopped = Completer<void>();
  var timedOut = false;

  bool get isStopped => stopped.isCompleted;

  void stop() {
    if (!stopped.isCompleted) stopped.complete();
  }

  HostCallError error() => timedOut
      ? HostCallError(
          SecureHttpFailure.timeout.code,
          SecureHttpFailure.timeout.message,
          reason: SecureHttpFailure.timeout.reason,
        )
      : HostCallError(
          SecureHttpFailure.aborted.code,
          SecureHttpFailure.aborted.message,
          reason: SecureHttpFailure.aborted.reason,
        );
}
