/// The one request of the update check, and the seam tests replace
/// (add-open-distribution design D8, task 2.8).
///
/// [ReleasesTransport] sends a [ReleasesRequest] and returns the whole
/// answer, or throws [ReleasesTransportException]. Production uses
/// [SecureReleasesTransport] on `golpo_plugin_host`'s [SecureHttpClient] (the
/// same hardened client the host uses for its own repository lookups; this
/// is not a plugin request and does not go through the plugin host): HTTPS
/// on port 443 to [releasesApiHost] only, public addresses only, no proxy,
/// no cookie jar, no redirect followed, the body capped at
/// [releaseResponseMaxBytes] and the whole request ended after
/// [updateCheckDeadline].
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:golpo/features/updates/update_check_policy.dart';
import 'package:golpo_core/golpo_core.dart' show DomainAllowlist;
import 'package:golpo_plugin_host/golpo_plugin_host.dart'
    show
        SecureHttpClient,
        SecureHttpException,
        SecureHttpFailure,
        SecureHttpRequest;

/// One GET to the releases API.
final class ReleasesRequest {
  const ReleasesRequest(this.url, this.headers);

  /// `https://api.github.com/repos/<owner>/<name>/releases/latest`.
  final Uri url;

  /// Exactly: `accept`, `user-agent` and, with a stored ETag,
  /// `if-none-match`. Nothing else.
  final Map<String, String> headers;
}

/// One answer, read whole.
final class ReleasesAnswer {
  const ReleasesAnswer(this.status, this.headers, this.body);

  final int status;

  /// Header names in lower case, first value of each.
  final Map<String, String> headers;

  /// The body; empty unless [status] is 200.
  final Uint8List body;
}

/// Why no answer arrived.
enum ReleasesTransportFailure {
  /// Name lookup, connection or deadline: the device looks offline.
  offline,

  /// TLS, protocol, address-safety, redirect target or size failure.
  refused,

  /// The body was larger than [releaseResponseMaxBytes].
  tooLarge,
}

/// Thrown by [ReleasesTransport.get].
final class ReleasesTransportException implements Exception {
  const ReleasesTransportException(this.failure);

  final ReleasesTransportFailure failure;

  @override
  String toString() => 'ReleasesTransportException(${failure.name})';
}

/// Sends the update check's request.
abstract interface class ReleasesTransport {
  /// Sends [request]; throws [ReleasesTransportException] only.
  Future<ReleasesAnswer> get(ReleasesRequest request);
}

/// [ReleasesTransport] on [SecureHttpClient], limited to [releasesApiHost].
final class SecureReleasesTransport implements ReleasesTransport {
  SecureReleasesTransport([SecureHttpClient? client])
    : _client =
          client ??
          SecureHttpClient(
            allowlist: DomainAllowlist.parse(const [releasesApiHost]),
          );

  final SecureHttpClient _client;

  @override
  Future<ReleasesAnswer> get(ReleasesRequest request) async {
    final deadline = Completer<void>();
    final timer = Timer(updateCheckDeadline, deadline.complete);
    try {
      final response = await _client.send(secureRequestFor(request, deadline));
      final headers = {
        for (final MapEntry(:key, :value) in response.headers.entries)
          if (value.isNotEmpty) key.toLowerCase(): value.first,
      };
      // not-a-limit: HTTP status OK
      if (response.statusCode != 200) {
        response.abort();
        return ReleasesAnswer(response.statusCode, headers, Uint8List(0));
      }
      return ReleasesAnswer(200, headers, await response.readBytes());
    } on SecureHttpException catch (e) {
      throw ReleasesTransportException(switch (e.failure) {
        SecureHttpFailure.dnsFailed ||
        SecureHttpFailure.connectFailed ||
        SecureHttpFailure.timeout ||
        SecureHttpFailure.aborted => ReleasesTransportFailure.offline,
        SecureHttpFailure.responseTooLarge => ReleasesTransportFailure.tooLarge,
        _ => ReleasesTransportFailure.refused,
      });
    } finally {
      timer.cancel();
    }
  }
}

/// The [SecureHttpRequest] for [request]: GET, no body, no redirect
/// followed, the body capped at [releaseResponseMaxBytes], aborted when
/// [deadline] completes. Public for tests.
SecureHttpRequest secureRequestFor(
  ReleasesRequest request,
  Completer<void> deadline,
) => SecureHttpRequest(
  request.url.toString(),
  headers: request.headers,
  maxResponseBytes: releaseResponseMaxBytes,
  cancelled: deadline.future,
  followRedirects: false,
);
