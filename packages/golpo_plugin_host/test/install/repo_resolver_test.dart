// Tests for the repository resolver (task 5.16 of add-plugin-runtime; design
// D14): strict address recognition, the latest-release lookup against
// recorded API documents under test/fixtures/github/, `.golpo` filtering,
// choice data, and the offline and rate-limit mapping. Loopback fake server
// only; no real network.
import 'dart:io';

import 'package:golpo_core/golpo_core.dart' show PackageError, PackageErrorCode;
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/fake_release_server.dart';

const _api = 'https://$fakeApiHost/repos/acme/store-plugin/releases/latest';

/// The recorded API document [name]; the tests run from the package or
/// from the repository root.
List<int> _fixture(String name) {
  for (final base in [
    'test/fixtures/github',
    'packages/golpo_plugin_host/test/fixtures/github',
  ]) {
    final file = File('$base/$name');
    if (file.existsSync()) return file.readAsBytesSync();
  }
  throw StateError('fixture $name not found');
}

final _acme = RepositoryAddress.tryParse(
  'https://github.com/acme/store-plugin',
)!;

Matcher _lookupFailed(RepositoryLookupFailure failure) =>
    isA<RepositoryLookupException>().having(
      (e) => e.failure,
      'failure',
      failure,
    );

final class _OfflineResolver implements HostResolver {
  @override
  Future<List<InternetAddress>> lookup(String host) =>
      throw const SocketException('Failed host lookup');
}

void main() {
  group('address recognition', () {
    test('accepts a repository address and its usual spellings', () {
      for (final text in [
        'https://github.com/acme/store-plugin',
        'https://github.com/acme/store-plugin/',
        'https://github.com/acme/store-plugin.git',
        '  https://github.com/acme/store-plugin  ',
        'HTTPS://GitHub.com/acme/store-plugin',
      ]) {
        final address = RepositoryAddress.tryParse(text);
        expect(address?.name, 'acme/store-plugin', reason: text);
        expect(address?.url, 'https://github.com/acme/store-plugin');
      }
    });

    test('rejects look-alike hosts, extra paths, credentials and more', () {
      for (final text in [
        'http://github.com/acme/store-plugin',
        'https://github.com.evil.example/acme/store-plugin',
        'https://evil-github.com/acme/store-plugin',
        'https://www.github.com/acme/store-plugin',
        'https://api.github.com/acme/store-plugin',
        'https://github.com@evil.example/acme/store-plugin',
        'https://user:pw@github.com/acme/store-plugin',
        'https://github.com:8443/acme/store-plugin',
        'https://github.com/acme',
        'https://github.com/',
        'https://github.com/acme/store-plugin/releases',
        'https://github.com/acme/store-plugin/../other',
        'https://github.com/acme/../store-plugin',
        'https://github.com/acme/..',
        'https://github.com/acme/store-plugin?tab=readme',
        'https://github.com/acme/store-plugin#readme',
        'https://github.com/acme/store%2Dplugin',
        r'https://github.com/acme\store-plugin',
        'https://github.com//store-plugin',
        'https://github.com/ac me/store-plugin',
        'https://example.org/about',
        'github.com/acme/store-plugin',
        '',
      ]) {
        expect(RepositoryAddress.tryParse(text), isNull, reason: text);
      }
    });
  });

  group('latest release lookup', () {
    late FakeReleaseServer server;
    late RepositoryResolver resolver;

    setUp(() async {
      server = await FakeReleaseServer.start();
      addTearDown(server.close);
      resolver = server.resolver();
    });

    test('keeps only https .golpo assets of the recorded release', () async {
      server.serve(_api, _fixture('latest-release.json'));

      final release = await resolver.latestRelease(_acme);

      expect(release.tag, 'v1.3.0');
      expect(release.version, '1.3.0');
      expect([for (final a in release.assets) a.name], ['store-plugin.golpo']);
      expect(
        release.onlyAsset?.url,
        'https://cdn.example.org/acme/store-plugin/v1.3.0/store-plugin.golpo',
      );
    });

    test('sends no credentials, cookies or redirect-following', () async {
      server.serve(_api, _fixture('latest-release.json'));

      await resolver.latestRelease(_acme);

      final request = server.requests.single;
      expect(request.method, 'GET');
      expect(request.host, startsWith(fakeApiHost));
      expect(request.path, '/repos/acme/store-plugin/releases/latest');
      for (final name in ['authorization', 'cookie', 'proxy-authorization']) {
        expect(request.header(name), isNull, reason: name);
      }
    });

    test('several assets come back as a choice and download nothing', () async {
      server.serveLatestRelease(
        'acme',
        'store-plugin',
        tag: 'v1.3.0',
        assets: ['a.golpo', 'b.golpo', 'notes.txt'],
      );

      final release = await resolver.latestRelease(_acme);

      expect([for (final a in release.assets) a.name], ['a.golpo', 'b.golpo']);
      expect(release.onlyAsset, isNull);
      expect([
        for (final r in server.requests) r.host,
      ], isNot(contains(fakeAssetHost)));
    });

    test('the chosen asset is an install source of kind repo', () async {
      server.serveLatestRelease(
        'acme',
        'store-plugin',
        tag: 'v1.3.0',
        assets: ['a.golpo'],
      );
      server.servePackage(
        'https://$fakeAssetHost/acme/store-plugin/v1.3.0/a.golpo',
        'unsigned-minimal',
      );

      final release = await resolver.latestRelease(_acme);
      final source = release.source(release.assets.single, server.fetcher());

      expect(source.kind, InstallSourceKind.repo);
      expect(source.origin, 'https://github.com/acme/store-plugin');
      final bytes = [await for (final c in source.open()) ...c];
      expect(bytes, server.package('unsigned-minimal'));
    });

    test('a release without a .golpo asset is no package', () async {
      server.serve(_api, _fixture('latest-release-no-package.json'));

      await expectLater(
        resolver.latestRelease(_acme),
        throwsA(_lookupFailed(RepositoryLookupFailure.noPackage)),
      );
    });

    test('a pre-release answer is not used', () async {
      server.serve(_api, _fixture('latest-release-prerelease.json'));

      await expectLater(
        resolver.latestRelease(_acme),
        throwsA(_lookupFailed(RepositoryLookupFailure.noPackage)),
      );
    });

    test('no release (404) is no package', () async {
      server.serve(_api, _fixture('not-found.json'));
      server.failApi('acme', 'store-plugin', 404);

      await expectLater(
        resolver.latestRelease(_acme),
        throwsA(_lookupFailed(RepositoryLookupFailure.noPackage)),
      );
    });

    test(
      'rate limiting and server errors are unavailable with Retry',
      () async {
        for (final status in [403, 429, 500, 503]) {
          server.failApi('acme', 'store-plugin', status);
          await expectLater(
            resolver.latestRelease(_acme),
            throwsA(_lookupFailed(RepositoryLookupFailure.unavailable)),
            reason: '$status',
          );
        }
        expect(RepositoryLookupFailure.unavailable.canRetry, isTrue);
        expect(RepositoryLookupFailure.noPackage.canRetry, isFalse);
      },
    );

    test('a recorded rate-limit body is not read as a release', () async {
      server.harness.on(_api, (r) {
        r.response.statusCode = 403;
        r.response.add(_fixture('rate-limited.json'));
        return r.response.close();
      });

      await expectLater(
        resolver.latestRelease(_acme),
        throwsA(_lookupFailed(RepositoryLookupFailure.unavailable)),
      );
    });

    test('an unreadable or oversized answer is unavailable', () async {
      server.serve(_api, 'not json'.codeUnits);
      await expectLater(
        resolver.latestRelease(_acme),
        throwsA(_lookupFailed(RepositoryLookupFailure.unavailable)),
      );
      server.serveOversized(_api, releaseDocumentMaxBytes + 1);
      await expectLater(
        resolver.latestRelease(_acme),
        throwsA(_lookupFailed(RepositoryLookupFailure.unavailable)),
      );
    });

    test('a redirect from the API is not followed', () async {
      server.redirect(_api, 'https://$fakeAssetHost/elsewhere');
      server.serve(
        'https://$fakeAssetHost/elsewhere',
        _fixture('latest-release.json'),
      );

      await expectLater(
        resolver.latestRelease(_acme),
        throwsA(_lookupFailed(RepositoryLookupFailure.unavailable)),
      );
      expect([
        for (final r in server.requests) r.host,
      ], isNot(contains(fakeAssetHost)));
    });

    test('offline is unavailable with Retry', () async {
      final offline = RepositoryResolver(
        resolver: _OfflineResolver(),
        apiHostForTesting: fakeApiHost,
      );

      await expectLater(
        offline.latestRelease(_acme),
        throwsA(_lookupFailed(RepositoryLookupFailure.unavailable)),
      );
    });
  });

  test('a link that is not a package explains the accepted links', () {
    final outcome = PackageInvalid(const [
      PackageError(PackageErrorCode.packageUnreadable),
    ]);
    expect(linkKindsExplanation(outcome), acceptedLinksMessage);
    expect(
      linkKindsExplanation(
        const PackageDownloadRefused(PackageFetchFailure.notFound),
      ),
      isNull,
    );
  });
}
