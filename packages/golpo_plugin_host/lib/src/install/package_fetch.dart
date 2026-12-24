/// The package fetcher (task 5.15 of add-plugin-runtime; design D14;
/// plugin-management spec, "Package downloads follow secure redirects").
///
/// A host-owned download path for `.golpo` packages, separate from
/// `host.fetch`: a package link may point at any public HTTPS host, and
/// release asset links usually redirect to another download host. Trust
/// never comes from the URL; the installer runs every check of D9 on the
/// bytes this produces.
///
/// ## One download ([PackageFetcher.open])
///
/// Each hop is one request through the [SecureHttpClient] with redirects
/// turned off and an allowlist of exactly that hop's host, so every hop gets
/// all of the client's checks (D5): `https` only, no userinfo, port 443, no
/// IP literals, every resolved address public (or no connection is made),
/// connect to the vetted address, certificate checked against the name,
/// bounded response head, timeouts. The fetcher adds the redirect rules:
///
/// * at most [packageMaxRedirects] redirects; the next redirect response
///   refuses the download ([PackageFetchFailure.redirectNotFollowed]);
/// * a `Location` is resolved against the current URL; a target that is
///   not `https` (an `http` downgrade included) is refused as
///   [PackageFetchFailure.insecure] before it is resolved or contacted;
/// * a target already visited in this download is a loop and refuses the
///   download at once, without contacting it again;
/// * a target that is an IP literal is refused before any request:
///   [PackageFetchFailure.privateAddress] when it is not public.
///
/// The final response must be `200`. Its body is streamed through the
/// client's counter with [maxArchiveBytes] as the budget: the stream fails
/// with [PackageFetchFailure.tooLarge] as soon as more bytes arrive (a
/// declared `Content-Length` above the budget fails before reading, a
/// smaller one is never trusted), so nothing past the budget is buffered.
///
/// Errors are [PackageFetchException]s with a fixed, plain [userMessage];
/// their [PackageFetchException.detail] names at most a host and a status,
/// never a path, query string or header.
///
/// ## Development hosts
///
/// Every hop's client is made with `developmentHosts: true`
/// (add-reference-plugins D9, task 4.18), so link installs from the mock
/// store work in development builds. That has no effect at all unless the
/// build defines `GOLPO_DEV_HOSTS`, which no store or release target does
/// (see `services/dev_hosts.dart`); then, for the fixed development names
/// only, the client trusts the development CA alone and accepts the one
/// configured non-public address. Every rule above still applies to every
/// hop, and trust still comes only from the hash and signature checks of
/// the installer: a development host never raises it.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/net_io.dart';

import '../policy.dart';
import '../services/dev_hosts.dart' show DevHostOverrides;
import '../services/secure_http_client.dart';
import 'install_source.dart';
import 'update_check_store.dart' show usableValidator;

/// Why a package download was refused.
enum PackageFetchFailure {
  /// The link, or a redirect target, is not `https` (spec text).
  insecure('Plugins can only be downloaded over a secure connection'),

  /// Too many redirects, a redirect loop or a redirect target that cannot
  /// be used.
  redirectNotFollowed(
    'This link could not be followed to a plugin package. It redirects too '
    'many times or to an address that cannot be used.',
  ),

  /// The link, or a redirect target, leads to a local or private network
  /// address.
  privateAddress(
    'This link leads to a local or private network address, which Golpo '
    'does not download plugins from.',
  ),

  /// The link cannot be used for a download (malformed, userinfo, another
  /// port, a public IP literal).
  invalidLink('This link cannot be used to download a plugin.'),

  /// The server answered 404 or 410.
  notFound('No plugin package was found at this link.'),

  /// The body grew past the package size limit.
  tooLarge('The plugin package is larger than Golpo allows.'),

  /// The host could not be reached, the connection failed or the server
  /// answered with another status.
  unavailable(
    'The plugin could not be downloaded right now. Check your connection '
    'and try again.',
  );

  const PackageFetchFailure(this.userMessage);

  /// Plain words for the user.
  final String userMessage;
}

/// A refused package download.
final class PackageFetchException implements Exception {
  PackageFetchException(this.failure, [this.detail]);

  final PackageFetchFailure failure;

  /// Host-side diagnostic text: at most a host name and a status or reason
  /// token, never a path or query string.
  final String? detail;

  /// Plain words for the user.
  String get userMessage => failure.userMessage;

  @override
  String toString() =>
      'PackageFetchException(${failure.name}'
      '${detail == null ? '' : ': $detail'})';
}

/// Downloads `.golpo` packages over HTTPS with the redirect, address and
/// size rules of design D14. Holds no state between downloads.
final class PackageFetcher {
  /// [trustedRootsForTesting] exists for tests with a throwaway CA only
  /// (see [SecureHttpClient]); production code never passes it.
  /// [developmentHostsForTesting] replaces the development defines in tests
  /// (see [SecureHttpClient]); it is ignored without `GOLPO_DEV_HOSTS`, and
  /// production code never passes it.
  PackageFetcher({
    this._resolver = const SystemHostResolver(),
    this._connector = const SystemPinnedConnector(),
    this._timeouts = const SecureHttpTimeouts(),
    SecurityContext? trustedRootsForTesting,
    DevHostOverrides? developmentHostsForTesting,
  }) : _roots = trustedRootsForTesting,
       _devOverrides = developmentHostsForTesting;

  final HostResolver _resolver;
  final PinnedConnector _connector;
  final SecureHttpTimeouts _timeouts;
  final SecurityContext? _roots;
  final DevHostOverrides? _devOverrides;

  /// The package at [url] as a single-subscription stream. Nothing is
  /// requested until it is listened to; cancelling the subscription aborts
  /// the download. Fails with a [PackageFetchException] only.
  Stream<List<int>> open(String url) {
    final cancelled = Completer<void>();
    late final StreamController<List<int>> out;
    Future<void> run() async {
      try {
        final (response, _) = await _finalResponse(url, cancelled.future);
        await out.addStream(
          response.body.transform(
            StreamTransformer.fromHandlers(
              handleError: (error, stack, sink) =>
                  sink.addError(_asFetchFailure(error, redirected: true)),
            ),
          ),
          cancelOnError: true,
        );
      } on Object catch (e) {
        if (!cancelled.isCompleted) {
          out.addError(_asFetchFailure(e, redirected: false));
        }
      }
      if (!cancelled.isCompleted) await out.close();
    }

    out = StreamController<List<int>>(
      onListen: () => unawaited(run()),
      onCancel: () {
        if (!cancelled.isCompleted) cancelled.complete();
      },
    );
    return out.stream;
  }

  /// The whole package at [url] (see [open]).
  Future<Uint8List> fetchBytes(String url) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in open(url)) {
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  /// One download of [url] with where it ended (the manifest-link fetcher
  /// of task 5.23 resolves files beside the link and re-checks the final
  /// URL). The rules are those of [open]; [maxBytes] is the body budget,
  /// at most [maxArchiveBytes]. The returned body must be read or
  /// cancelled. Fails with a [PackageFetchException] only, before or while
  /// the body is read.
  Future<PackageDownload> download(
    String url, {
    int maxBytes = maxArchiveBytes,
  }) async {
    final budget = maxBytes.clamp(0, maxArchiveBytes);
    // Never completed: cancelling the body's subscription aborts instead.
    final cancelled = Completer<void>();
    final SecureHttpResponse response;
    final int redirects;
    try {
      (response, redirects) = await _finalResponse(
        url,
        cancelled.future,
        maxBytes: budget,
      );
    } on Object catch (e) {
      throw _asFetchFailure(e, redirected: false);
    }
    return PackageDownload._(
      finalUrl: response.url,
      redirects: redirects,
      body: response.body.transform(
        StreamTransformer.fromHandlers(
          handleError: (error, stack, sink) =>
              sink.addError(_asFetchFailure(error, redirected: true)),
        ),
      ),
    );
  }

  /// The package at [url] unless it is unchanged: [etag] and
  /// [lastModified] (validators recorded from an earlier answer) are sent as
  /// `If-None-Match` and `If-Modified-Since` on every hop, and a `304 Not
  /// Modified` gives a [ConditionalPackage] without bytes. Same rules,
  /// limits and errors as [fetchBytes].
  Future<ConditionalPackage> fetchIfChanged(
    String url, {
    String? etag,
    String? lastModified,
  }) async {
    final validators = {
      'if-none-match': ?usableValidator(etag),
      'if-modified-since': ?usableValidator(lastModified),
    };
    final cancelled = Completer<void>();
    try {
      final (response, _) = await _finalResponse(
        url,
        cancelled.future,
        headers: validators,
        acceptNotModified: validators.isNotEmpty,
      );
      // not-a-limit: HTTP status Not Modified
      if (response.statusCode == 304) {
        response.abort();
        return const ConditionalPackage();
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response.body) {
        builder.add(chunk);
      }
      return ConditionalPackage(
        bytes: builder.takeBytes(),
        etag: usableValidator(response.headers['etag']?.firstOrNull),
        lastModified: usableValidator(
          response.headers['last-modified']?.firstOrNull,
        ),
      );
    } on Object catch (e) {
      throw _asFetchFailure(e, redirected: false);
    }
  }

  Future<(SecureHttpResponse, int)> _finalResponse(
    String url,
    Future<void> cancelled, {
    int maxBytes = maxArchiveBytes,
    Map<String, String> headers = const {},
    bool acceptNotModified = false,
  }) async {
    var current = _firstUrl(url);
    final visited = <String>{};
    var redirects = 0;
    while (true) {
      if (!visited.add(current.toString())) {
        throw PackageFetchException(
          PackageFetchFailure.redirectNotFollowed,
          'redirect loop at ${current.host}',
        );
      }
      final SecureHttpResponse response;
      try {
        response = await _client(current).send(
          SecureHttpRequest(
            current.toString(),
            headers: headers,
            maxResponseBytes: maxBytes,
            cancelled: cancelled,
            followRedirects: false,
          ),
        );
      } on SecureHttpException catch (e) {
        throw _asFetchFailure(e, redirected: redirects > 0);
      }
      final status = response.statusCode;
      final locations = response.headers['location'];
      if (_redirectStatuses.contains(status) && locations != null) {
        response.abort();
        if (redirects == packageMaxRedirects) {
          throw PackageFetchException(
            PackageFetchFailure.redirectNotFollowed,
            'more than $packageMaxRedirects redirects',
          );
        }
        redirects++;
        if (locations.length != 1) {
          throw PackageFetchException(
            PackageFetchFailure.redirectNotFollowed,
            '${current.host} sent ${locations.length} Location headers',
          );
        }
        current = _redirectTarget(current, locations.single);
        continue;
      }
      // not-a-limit: HTTP status Not Modified
      if (status == 304 && acceptNotModified) return (response, redirects);
      // not-a-limit: HTTP status OK
      if (status != 200) {
        response.abort();
        throw PackageFetchException(
          // not-a-limit: HTTP statuses Not Found and Gone
          status == 404 || status == 410
              ? PackageFetchFailure.notFound
              : PackageFetchFailure.unavailable,
          '${current.host} answered $status',
        );
      }
      return (response, redirects);
    }
  }

  SecureHttpClient _client(Uri hop) => SecureHttpClient(
    allowlist: DomainAllowlist.parse([hop.host]),
    resolver: _resolver,
    connector: _connector,
    timeouts: _timeouts,
    trustedRootsForTesting: _roots,
    // add-reference-plugins D9: no effect without the build define
    // `GOLPO_DEV_HOSTS` (see the library comment).
    developmentHosts: true,
    developmentHostsForTesting: _devOverrides,
  );
}

/// One download started by [PackageFetcher.download].
final class PackageDownload {
  PackageDownload._({
    required this.finalUrl,
    required this.redirects,
    required this.body,
  });

  /// The URL the body comes from, after [redirects] redirects.
  final Uri finalUrl;

  /// How many redirects were followed (at most [packageMaxRedirects]).
  final int redirects;

  /// The body, single subscription, within the download's budget.
  /// Cancelling the subscription aborts the download. Fails with a
  /// [PackageFetchException].
  final Stream<List<int>> body;
}

/// The answer of a conditional download ([PackageFetcher.fetchIfChanged]).
final class ConditionalPackage {
  const ConditionalPackage({this.bytes, this.etag, this.lastModified});

  /// The package, or null when the server answered `304 Not Modified`.
  final Uint8List? bytes;

  /// The `ETag` of the answer, when it had a usable one.
  final String? etag;

  /// The `Last-Modified` of the answer, when it had a usable one.
  final String? lastModified;

  /// Whether nothing changed since the validators that were sent.
  bool get notModified => bytes == null;
}

/// An HTTPS package link, read through a [PackageFetcher] (kind
/// [InstallSourceKind.url]). The installer reads [open] into its staging
/// with its own archive limit, and validates only after the last byte.
final class UrlPackageSource implements InstallSource {
  UrlPackageSource(this.url, {required this._fetcher})
    : origin = boundedOrigin(displayPackageUrl(url));

  /// The link as given; never logged or shown whole (see [origin]).
  final String url;

  final PackageFetcher _fetcher;

  @override
  InstallSourceKind get kind => InstallSourceKind.url;

  /// The link without userinfo, query string or fragment, which may carry
  /// tokens.
  @override
  final String origin;

  @override
  Stream<List<int>> open() => _fetcher.open(url);
}

/// [url] as it may be stored and shown: scheme, host, port and path only.
/// Text that does not parse as a URL with a host is shown as nothing.
String displayPackageUrl(String url) {
  final uri = Uri.tryParse(url.trim());
  if (uri == null || !uri.hasAuthority) return '';
  return Uri(
    scheme: uri.scheme,
    host: uri.host,
    port: uri.hasPort ? uri.port : null,
    path: uri.path,
  ).toString();
}

// not-a-limit: HTTP redirect statuses (RFC 9110)
const Set<int> _redirectStatuses = {301, 302, 303, 307, 308};

/// One label of an IPv4 address in any form URL parsers accept: decimal,
/// octal or hex (`127.1`, `0x7f.0.0.1`, `2130706433`).
final _numericLabel = RegExp(r'^(0[xX][0-9A-Fa-f]*|[0-9]+)$');

/// Whether [host] is an IP literal (IPv6 in brackets or any IPv4 form)
/// rather than a name. Such a host is never contacted: a public one is
/// unusable, any other a private address.
bool _isAddressLiteral(String host) {
  if (host.startsWith('[') || host.contains(':')) return true;
  final labels = host.endsWith('.')
      ? host.substring(0, host.length - 1).split('.')
      : host.split('.');
  return labels.every(_numericLabel.hasMatch);
}

Uri _firstUrl(String url) {
  final uri = Uri.tryParse(url.trim());
  if (uri == null) {
    throw PackageFetchException(PackageFetchFailure.invalidLink, 'bad URL');
  }
  return _hop(uri, PackageFetchFailure.invalidLink);
}

Uri _redirectTarget(Uri current, String location) {
  final ref = Uri.tryParse(location.trim());
  final Uri target;
  try {
    if (ref == null) throw const FormatException();
    target = current.resolveUri(ref);
  } on FormatException {
    throw PackageFetchException(
      PackageFetchFailure.redirectNotFollowed,
      'bad redirect target from ${current.host}',
    );
  }
  return _hop(target, PackageFetchFailure.redirectNotFollowed);
}

/// [uri] checked before it is requested: `https` and a host that is a name,
/// not an address. The client checks the rest.
Uri _hop(Uri uri, PackageFetchFailure unusable) {
  if (uri.scheme.toLowerCase() != 'https') {
    throw PackageFetchException(PackageFetchFailure.insecure);
  }
  final host = uri.host;
  if (!uri.hasAuthority || host.isEmpty || host.contains('*')) {
    throw PackageFetchException(unusable, 'no usable host');
  }
  if (_isAddressLiteral(host)) {
    throw PackageFetchException(
      classifyAddressText(host).isPublic
          ? unusable
          : PackageFetchFailure.privateAddress,
      'address literal',
    );
  }
  try {
    DomainAllowlist.parse([host]);
  } on Object {
    throw PackageFetchException(unusable, 'unusable host name');
  }
  return uri.removeFragment();
}

PackageFetchException _asFetchFailure(
  Object error, {
  required bool redirected,
}) {
  if (error is PackageFetchException) return error;
  if (error is! SecureHttpException) {
    return PackageFetchException(PackageFetchFailure.unavailable, 'failed');
  }
  final failure = switch (error.failure) {
    SecureHttpFailure.insecureScheme => PackageFetchFailure.insecure,
    SecureHttpFailure.addressNotAllowed => PackageFetchFailure.privateAddress,
    SecureHttpFailure.responseTooLarge => PackageFetchFailure.tooLarge,
    SecureHttpFailure.tooManyRedirects =>
      PackageFetchFailure.redirectNotFollowed,
    SecureHttpFailure.domainNotAllowed || SecureHttpFailure.invalidRequest =>
      redirected
          ? PackageFetchFailure.redirectNotFollowed
          : PackageFetchFailure.invalidLink,
    SecureHttpFailure.dnsFailed ||
    SecureHttpFailure.connectFailed ||
    SecureHttpFailure.tlsFailed ||
    SecureHttpFailure.timeout ||
    SecureHttpFailure.protocolError ||
    SecureHttpFailure.aborted => PackageFetchFailure.unavailable,
  };
  // The client's reason token only: its detail can name addresses.
  return PackageFetchException(failure, error.failure.reason);
}
