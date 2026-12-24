/// A local fake release server for the package fetcher, repository resolver
/// and link-update tasks (PLG-515, PLG-516, PLG-518): an [HttpsHarness]
/// (loopback TLS, TEST ONLY certificates, fake DNS, recorded requests) with
/// helpers that serve `.golpo` packages from the committed fixture set,
/// redirect chains, an oversized body and a GitHub-style "latest release"
/// JSON document. Nothing touches the real network.
///
/// Hosts must be among `exampleHosts` (the test certificate's names), so a
/// repository is served by `api.example.org` and its assets by
/// `cdn.example.org`; the resolver under test is pointed at those bases.
library;

import 'dart:convert';
import 'dart:io';

import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/package_archive.dart'
    show bundleSource, manifestBytes;

import 'fixture_set.dart';
import 'https_harness.dart';

/// Where release API documents live in tests.
const fakeApiHost = 'api.example.org';

/// Where release assets live in tests.
const fakeAssetHost = 'cdn.example.org';

/// The fake server; close it with [close].
final class FakeReleaseServer {
  FakeReleaseServer._(this.harness, this._fixtures);

  static Future<FakeReleaseServer> start() async =>
      FakeReleaseServer._(await HttpsHarness.start(), FixtureSet.read());

  final HttpsHarness harness;
  final FixtureSet _fixtures;

  /// Every request received, in order.
  List<ReceivedRequest> get requests => harness.requests;

  /// Bytes of the committed good package `good/<name>.golpo`.
  List<int> package(String name) =>
      File('${_fixtures.root.path}/good/$name.golpo').readAsBytesSync();

  /// Serves [bytes] at [url].
  void serve(String url, List<int> bytes) => harness.on(url, (r) {
    r.response.add(bytes);
    return r.response.close();
  });

  /// Serves [bytes] at [url] with the validators [etag] and [lastModified]
  /// (either may be null). A request that sends the same value in
  /// `If-None-Match` or `If-Modified-Since` gets `304 Not Modified` and no
  /// body.
  void serveConditional(
    String url,
    List<int> bytes, {
    String? etag,
    String? lastModified,
  }) => harness.on(url, (r) {
    if (_notModified(r, etag, lastModified)) {
      r.response.statusCode = HttpStatus.notModified;
      return r.response.close();
    }
    if (etag != null) r.response.headers.set('etag', etag);
    if (lastModified != null) {
      r.response.headers.set('last-modified', lastModified);
    }
    r.response.add(bytes);
    return r.response.close();
  });

  /// Serves the good fixture package [name] at [url].
  void servePackage(String url, String name) => serve(url, package(name));

  /// Redirects [from] to [to] with [status].
  void redirect(String from, String to, {int status = 302}) =>
      harness.redirect(from, to, status: status);

  /// Redirects `<base>/hop1`, `<base>/hop2`, ... through [hops] redirects to
  /// [target] and returns the first URL.
  String redirectChain(String base, int hops, String target) {
    for (var i = 1; i <= hops; i++) {
      redirect('$base/hop$i', i == hops ? target : '$base/hop${i + 1}');
    }
    return '$base/hop1';
  }

  /// Serves a body of [bytes] zero bytes at [url], so a size limit trips.
  void serveOversized(String url, int bytes) => harness.on(url, (r) {
    r.response.add(List<int>.filled(bytes, 0));
    return r.response.close();
  });

  /// Serves an endless body of zero bytes in 64 KB chunks at [url], with
  /// no declared length, until the client goes away (or [maxBytes] were
  /// written, so a broken client cannot hang a test forever).
  void serveEndless(String url, {int maxBytes = 64 * 1024 * 1024}) =>
      harness.on(url, (r) async {
        final chunk = List<int>.filled(64 * 1024, 0);
        for (var sent = 0; sent < maxBytes; sent += chunk.length) {
          r.response.add(chunk);
          await r.response.flush();
        }
        await r.response.close();
      });

  /// A package fetcher wired to this server (fake DNS, the recording
  /// connector, the TEST ONLY CA), carrying the harness's development-host
  /// settings ([harnessDevHosts]): in a `-DGOLPO_DEV_HOSTS=true` run every
  /// fetcher test also proves its rule with the development path compiled
  /// in, for hosts that are not on its list.
  PackageFetcher fetcher() => PackageFetcher(
    resolver: harness.resolver,
    connector: harness.connector,
    trustedRootsForTesting: testCaContext(),
    developmentHostsForTesting: harnessDevHosts(),
  );

  /// Serves the "latest release" document of `<owner>/<repo>` at
  /// `https://api.example.org/repos/<owner>/<repo>/releases/latest` with
  /// one asset per name in [assets] (with [etag] as the document's `ETag`,
  /// and `304` for a request that sends it back), each downloadable from
  /// `https://cdn.example.org/<owner>/<repo>/<tag>/<name>`.
  void serveLatestRelease(
    String owner,
    String repo, {
    required String tag,
    required List<String> assets,
    bool prerelease = false,
    String? etag,
  }) {
    final document = jsonEncode({
      'tag_name': tag,
      'prerelease': prerelease,
      'assets': [
        for (final name in assets)
          {
            'name': name,
            'browser_download_url':
                'https://$fakeAssetHost/$owner/$repo/$tag/$name',
          },
      ],
    });
    harness.on('https://$fakeApiHost/repos/$owner/$repo/releases/latest', (r) {
      if (_notModified(r, etag, null)) {
        r.response.statusCode = HttpStatus.notModified;
        return r.response.close();
      }
      if (etag != null) r.response.headers.set('etag', etag);
      r.response.headers.contentType = ContentType.json;
      r.response.write(document);
      return r.response.close();
    });
  }

  /// Makes the repository API answer [status] (for example 403 or 404).
  void failApi(String owner, String repo, int status) => harness.on(
    'https://$fakeApiHost/repos/$owner/$repo/releases/latest',
    (r) {
      r.response.statusCode = status;
      return r.response.close();
    },
  );

  /// Serves a small HTML page at [url] (a link that is not a package).
  void serveWebPage(String url) => harness.on(url, (r) {
    r.response.headers.contentType = ContentType.html;
    r.response.write('<html><body>About us</body></html>');
    return r.response.close();
  });

  /// A repository resolver wired to this server: the API host is
  /// [fakeApiHost] (fake DNS, the recording connector, the TEST ONLY CA).
  RepositoryResolver resolver() => RepositoryResolver(
    resolver: harness.resolver,
    connector: harness.connector,
    apiHostForTesting: fakeApiHost,
    trustedRootsForTesting: testCaContext(),
  );

  /// Serves an unsigned unpacked package (task 5.23): a `manifest.json` at
  /// [manifestUrl] naming [bundleName] with the hash of [bundle] (default:
  /// a tiny valid bundle), and, unless [serveBundle] is false, the bundle
  /// beside it. [bundleBody] replaces the bytes served as the bundle (a
  /// different body, so the hash no longer matches). Nothing is served for
  /// `signature` or an icon, so they are not found. Returns the bundle URL
  /// as the manifest's directory names it.
  String serveManifest(
    String manifestUrl, {
    String bundleName = 'plugin.js',
    List<int>? bundle,
    List<int>? bundleBody,
    bool serveBundle = true,
  }) {
    final bytes = bundle ?? utf8.encode(bundleSource);
    serve(manifestUrl, manifestBytes(bundleName: bundleName, bundle: bytes));
    final bundleUrl = Uri.parse(manifestUrl).resolve(bundleName).toString();
    if (serveBundle) serve(bundleUrl, bundleBody ?? bytes);
    return bundleUrl;
  }

  Future<void> close() => harness.close();
}

/// Whether [r] carries the validators the server currently has.
bool _notModified(HttpRequest r, String? etag, String? lastModified) {
  final none = r.headers.value('if-none-match');
  final since = r.headers.value('if-modified-since');
  return (etag != null && none == etag) ||
      (lastModified != null && since == lastModified);
}
