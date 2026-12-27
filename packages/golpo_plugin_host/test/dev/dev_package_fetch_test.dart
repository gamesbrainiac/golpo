// Development hosts in the package fetcher (add-reference-plugins design
// D9, task 4.18): link installs from the mock store in development builds.
//
// Run twice: by default (no define: every build that is not a development
// build) and with the define, as
// `dart -DGOLPO_DEV_HOSTS=true test --compiler=source test/dev/dev_package_fetch_test.dart`
// (`dart test` has no -D option of its own; tools/test.sh does both). Every
// case states what it expects in both runs: without the define a link to
// the mock store is refused like a link to any private address.
//
// Hermetic: DNS is a fake, connections go to loopback TLS servers with TEST
// ONLY certificates. The "development CA" is the TEST ONLY untrusted CA;
// the "platform roots" are the TEST ONLY CA. Packages are signed with the
// repository's public TEST ONLY unknown publisher key, as the mock store's
// package is (tools/mock-store/scripts/build-plugin.sh); no first-party key
// is used or made.
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/src/services/dev_hosts.dart';
import 'package:golpo_plugin_host/src/testing/test_certificates.dart';
import 'package:plugin_fixtures/generator.dart' show pinnedLabel, unknownLabel;
import 'package:test/test.dart';

import '../support/https_harness.dart';
import '../support/install_residue.dart';
import '../support/package_archive.dart' show bundleSource;
import '../support/package_signer.dart';
import '../support/zip_builder.dart';

const _on = golpoDevHosts;
const _store = devMockStoreHost;
const _id = 'org.golpo.mockstore';
const _archiveLink = 'https://$_store/plugins/$_id.golpo';
const _manifestLink = 'https://$_store/plugins/$_id/manifest.json';
const _bundleUrl = 'https://$_store/plugins/$_id/plugin.js';
const _signatureUrl = 'https://$_store/plugins/$_id/signature';

final _emulator = InternetAddress('10.0.2.2');
final _otherPrivate = InternetAddress('10.0.2.3');

/// What the mock store's manifest declares (plugins/org.golpo.mockstore).
const _overrides = <String, Object?>{
  'id': _id,
  'name': 'Mock Store',
  'capabilities': ['account', 'search', 'source'],
  'permissions': {
    'network': [_store],
    'signIn': [_store],
    'secureStorage': true,
  },
};

String get _devCaPem => utf8.decode(TestCertificates.instance.untrustedCaPem);

final class _Ctx implements MigrationContext {
  _Ctx(this.db);
  final LibraryDatabase db;

  @override
  Future<void> execute(String sql, [List<Object?> parameters = const []]) =>
      db.customStatement(sql, parameters);

  @override
  Future<List<Map<String, Object?>>> select(
    String sql, [
    List<Object?> parameters = const [],
  ]) async => [for (final r in await db.customSelect(sql).get()) r.data];
}

/// A loopback HTTPS "mock store": a leaf by the development CA for the
/// development names and `cdn.example.org` (so a public, unlisted host
/// presenting a development-CA certificate can be tried). Routes by
/// `host/path`; anything else is 404. Records `host/path` of every request.
final class _DevStore {
  _DevStore._(this._server);

  static Future<_DevStore> start() async {
    final certs = TestCertificates.instance;
    final server = await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      SecurityContext()
        ..useCertificateChainBytes(
          certs.leafPem([
            _store,
            ...devFixtureHosts,
            'cdn.example.org',
          ], untrusted: true),
        )
        ..usePrivateKeyBytes(certs.leafKeyPem),
    );
    final store = _DevStore._(server);
    server.listen(store._serve, onError: (Object _) {});
    return store;
  }

  final HttpServer _server;
  final routes = <String, Future<void> Function(HttpResponse)>{};
  final requests = <String>[];

  int get port => _server.port;

  void serve(String url, List<int> bytes) => routes[_key(url)] = (r) {
    r.add(bytes);
    return r.close();
  };

  void redirect(String url, String location) => routes[_key(url)] = (r) {
    r
      ..statusCode = 302
      ..headers.set('location', location);
    return r.close();
  };

  void status(String url, int code) => routes[_key(url)] = (r) {
    r.statusCode = code;
    return r.close();
  };

  /// Requests received, as `https://host/path`.
  List<String> get urls => [for (final r in requests) 'https://$r'];

  static String _key(String url) {
    final uri = Uri.parse(url);
    return '${uri.host}${uri.path}';
  }

  Future<void> _serve(HttpRequest request) async {
    await request.drain<void>();
    final key = '${request.headers.host}${request.uri.path}';
    requests.add(key);
    final handler = routes[key];
    try {
      if (handler == null) {
        request.response.statusCode = 404;
        await request.response.close();
      } else {
        await handler(request.response);
      }
    } on Object {
      // The client went away.
    }
  }

  Future<void> close() => _server.close(force: true);
}

/// `developmentHosts: true` as an argument in code (not in a comment).
final _asks = RegExp(r'developmentHosts: true[,)]');

Matcher _refused(PackageFetchFailure failure) =>
    isA<PackageDownloadRefused>().having((o) => o.failure, 'failure', failure);

Matcher _invalid(PackageErrorCode code) =>
    isA<PackageInvalid>().having((o) => o.error.code, 'code', code);

Matcher _fetchFails(PackageFetchFailure failure) => throwsA(
  isA<PackageFetchException>().having((e) => e.failure, 'failure', failure),
);

void main() {
  late HttpsHarness h; // the platform-CA world (TEST ONLY CA)
  late _DevStore dev; // the mock store (development CA)
  late TestSigningKey unknown; // TEST ONLY unknown publisher key
  late Directory tmp;
  late LibraryDatabase db;
  late PluginInstaller installer;
  late InstallState before;
  late List<ConsentRequest> consents;

  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    unknown = await TestSigningKey.fromLabel(unknownLabel);
  });

  setUp(() async {
    h = await HttpsHarness.start();
    dev = await _DevStore.start();
    // The development address leads to the mock store; every other
    // address to the platform-CA world.
    h.connector.route = (a) => a == _emulator ? dev.port : h.relay.port;
    h.resolver.answer(_store, [_emulator]);
    tmp = Directory.systemTemp.createTempSync('golpo-dev-package-fetch-');
    db = LibraryDatabase(NativeDatabase.memory());
    addTearDown(() async {
      await db.close();
      tmp.deleteSync(recursive: true);
      await dev.close();
      await h.close();
    });
    for (final step in pluginLibraryFeature().steps) {
      await step.apply(_Ctx(db));
    }
    // The keyring lists one TEST ONLY key that signs nothing here; the
    // mock store's signer (the unknown publisher key) is not in it.
    final keyring = await TestSigningKey.fromLabel(pinnedLabel);
    installer = PluginInstaller(
      db: db,
      trustStore: TrustStore(
        db,
        firstParty: FirstPartyKeys.of([keyring.key], productBuild: false),
      ),
      root: tmp,
      storeSafe: false,
    );
    consents = [];
    before = await InstallState.capture(tmp, db);
  });

  PackageFetcher fetcher({
    String address = '10.0.2.2',
    String? caPem,
    bool fixtures = false,
  }) => PackageFetcher(
    resolver: h.resolver,
    connector: h.connector,
    trustedRootsForTesting: testCaContext(),
    developmentHostsForTesting: DevHostOverrides(
      address: address,
      caPem: caPem ?? _devCaPem,
      fixtures: fixtures,
    ),
  );

  /// The mock store's package as an archive, signed by the TEST ONLY
  /// unknown publisher key. [storedBundle] replaces the stored bundle
  /// (tampering); [signature] replaces the signature file.
  Future<Uint8List> archive({
    List<int>? storedBundle,
    List<int>? signature,
  }) async => buildZip(
    await signedPackageEntries(
      unknown,
      overrides: _overrides,
      storedBundle: storedBundle,
      signature: signature,
    ),
  );

  /// Serves the unpacked form beside [_manifestLink]: manifest, bundle
  /// (or [bundleBody]), icon and signature.
  Future<void> serveUnpacked({List<int>? bundleBody}) async {
    final entries = await signedPackageEntries(unknown, overrides: _overrides);
    for (final e in entries) {
      final url = Uri.parse(_manifestLink).resolve(e.name).toString();
      dev.serve(
        url,
        e.name == 'plugin.js' && bundleBody != null ? bundleBody : e.data,
      );
    }
  }

  Future<InstallOutcome> install(
    InstallSource source, {
    ConsentDecision decision = ConsentDecision.accept,
  }) => installer.install(
    source,
    consent: (request) async {
      consents.add(request);
      return decision;
    },
  );

  Future<InstallOutcome> installArchive(
    String url, {
    PackageFetcher? using,
    ConsentDecision decision = ConsentDecision.accept,
  }) => install(
    UrlPackageSource(url, fetcher: using ?? fetcher()),
    decision: decision,
  );

  Future<InstallOutcome> installUnpacked({PackageFetcher? using}) =>
      install(ManifestLinkSource(_manifestLink, fetcher: using ?? fetcher()));

  /// Without the define every development case is the same refusal: the
  /// mock store resolves to a private address, nothing is contacted and
  /// nothing is kept.
  Future<void> expectRefusedOff(InstallOutcome outcome) async {
    expect(outcome, _refused(PackageFetchFailure.privateAddress));
    expect(h.connector.connected, isEmpty);
    expect(dev.requests, isEmpty);
    expect(consents, isEmpty);
    await expectNoResidue(tmp, db, before);
  }

  group('the build (${_on ? 'GOLPO_DEV_HOSTS=true' : 'no define'})', () {
    test('the constant is what the build says', () {
      expect(golpoDevHosts, const bool.fromEnvironment('GOLPO_DEV_HOSTS'));
    });
  });

  group('link install from the mock store', () {
    test('archive form: installs through the real fetcher and validators, '
        'unverified (refused without the define)', () async {
      dev.serve(_archiveLink, await archive());

      final outcome = await installArchive(_archiveLink);

      if (!_on) return expectRefusedOff(outcome);
      expect(outcome, isA<Installed>());
      final plugin = (outcome as Installed).plugin;
      expect(plugin.pluginId, _id);
      expect(plugin.trust, TrustLevel.unverified);
      expect(plugin.signerKeyId, unknown.keyId);
      final request = consents.single;
      expect(request.trust, TrustLevel.unverified);
      expect(request.signerKeyId, unknown.keyId);
      expect(request.sourceKind, InstallSourceKind.url);
      expect(request.sourceOrigin, _archiveLink);
      expect(request.networkDomains, [_store]);
      expect(request.signInDomains, [_store]);
      expect(request.usesSecureStorage, isTrue);
      expect(h.connector.connected, [_emulator]);
      expect(h.connector.ports, [443]);
      expect(dev.urls, [_archiveLink]);
    });

    test('unpacked form: manifest, bundle and signature beside it, '
        'unverified (refused without the define)', () async {
      await serveUnpacked();

      final outcome = await installUnpacked();

      if (!_on) return expectRefusedOff(outcome);
      expect(outcome, isA<Installed>());
      final plugin = (outcome as Installed).plugin;
      expect(plugin.pluginId, _id);
      expect(plugin.trust, TrustLevel.unverified);
      expect(plugin.signerKeyId, unknown.keyId);
      expect(consents.single.trust, TrustLevel.unverified);
      expect(consents.single.sourceOrigin, _manifestLink);
      expect(dev.urls, containsAllInOrder([_manifestLink, _bundleUrl]));
      expect(dev.urls, contains(_signatureUrl));
      expect(h.connector.ports.toSet(), {443});
    });

    test('the consent flow still decides: declining keeps nothing '
        '(refused without the define)', () async {
      dev.serve(_archiveLink, await archive());

      final outcome = await installArchive(
        _archiveLink,
        decision: ConsentDecision.decline,
      );

      if (!_on) return expectRefusedOff(outcome);
      expect(outcome, isA<InstallCancelled>());
      expect(consents.single.trust, TrustLevel.unverified);
      await expectNoResidue(tmp, db, before);
    });

    test('the simulator loopback address works the same way', () async {
      h.resolver.answer(_store, [InternetAddress.loopbackIPv4]);
      h.connector.route = (_) => dev.port;
      final bytes = await archive();
      dev.serve(_archiveLink, bytes);

      final fetched = fetcher(address: '127.0.0.1').fetchBytes(_archiveLink);

      if (_on) {
        expect(await fetched, bytes);
      } else {
        await expectLater(
          fetched,
          _fetchFails(PackageFetchFailure.privateAddress),
        );
        expect(h.connector.connected, isEmpty);
      }
    });
  });

  group('validation still decides trust', () {
    test('a tampered archive from the mock store is damaged', () async {
      dev.serve(
        _archiveLink,
        await archive(storedBundle: utf8.encode('// swapped\n')),
      );

      final outcome = await installArchive(_archiveLink);

      if (!_on) return expectRefusedOff(outcome);
      expect(outcome, _invalid(PackageErrorCode.packageHashMismatch));
      expect(consents, isEmpty);
      await expectNoResidue(tmp, db, before);
    });

    test('a bad signature from the mock store is refused', () async {
      final forged = await TestSigningKey.generate();
      final manifest = packageManifest(
        bundle: utf8.encode(bundleSource),
        keyId: unknown.keyId,
        overrides: _overrides,
      );
      dev.serve(
        _archiveLink,
        await archive(
          signature: await forged.signatureFileFor(
            manifest,
            keyId: unknown.keyId,
          ),
        ),
      );

      final outcome = await installArchive(_archiveLink);

      if (!_on) return expectRefusedOff(outcome);
      expect(outcome, _invalid(PackageErrorCode.packageBadSignature));
      expect(consents, isEmpty);
      await expectNoResidue(tmp, db, before);
    });

    test('a tampered unpacked bundle from the mock store is damaged', () async {
      await serveUnpacked(bundleBody: utf8.encode('// swapped\n'));

      final outcome = await installUnpacked();

      if (!_on) return expectRefusedOff(outcome);
      expect(outcome, _invalid(PackageErrorCode.packageHashMismatch));
      expect(consents, isEmpty);
      await expectNoResidue(tmp, db, before);
    });

    test('a web page from the mock store is not a package', () async {
      dev.serve(_archiveLink, utf8.encode('<html><body>Hi</body></html>'));

      final outcome = await installArchive(_archiveLink);

      if (!_on) return expectRefusedOff(outcome);
      expect(outcome, isA<PackageInvalid>());
      expect(consents, isEmpty);
      await expectNoResidue(tmp, db, before);
    });
  });

  group('fetcher limits hold for the mock store', () {
    test('a body over the package budget is too large', () async {
      dev.serve(_archiveLink, List<int>.filled(maxArchiveBytes + 1, 0));

      await expectLater(
        fetcher().fetchBytes(_archiveLink),
        _fetchFails(
          _on
              ? PackageFetchFailure.tooLarge
              : PackageFetchFailure.privateAddress,
        ),
      );
    });

    test('404 is not found', () async {
      dev.status(_archiveLink, 404);

      await expectLater(
        fetcher().fetchBytes(_archiveLink),
        _fetchFails(
          _on
              ? PackageFetchFailure.notFound
              : PackageFetchFailure.privateAddress,
        ),
      );
    });

    test('plain http to the mock store: refused before any lookup', () async {
      await expectLater(
        fetcher().fetchBytes('http://$_store/plugins/$_id.golpo'),
        _fetchFails(PackageFetchFailure.insecure),
      );
      expect(h.resolver.lookups, isEmpty);
    });

    test('port 8443 (the mock store container port) is refused, nothing '
        'contacted: port 443 only', () async {
      await expectLater(
        fetcher().fetchBytes('https://$_store:8443/plugins/$_id.golpo'),
        _fetchFails(PackageFetchFailure.invalidLink),
      );
      expect(h.connector.connected, isEmpty);
      expect(dev.requests, isEmpty);
    });
  });

  group('listed name at another address or without the development CA', () {
    test('another private address: refused, nothing contacted', () async {
      h.resolver.answer(_store, [_otherPrivate]);
      dev.serve(_archiveLink, await archive());

      expect(
        await installArchive(_archiveLink),
        _refused(PackageFetchFailure.privateAddress),
      );
      expect(h.connector.connected, isEmpty);
    });

    test(
      'one of several answers is another private address: refused',
      () async {
        h.resolver.answer(_store, [_emulator, _otherPrivate]);

        await expectLater(
          fetcher().fetchBytes(_archiveLink),
          _fetchFails(PackageFetchFailure.privateAddress),
        );
        expect(h.connector.connected, isEmpty);
      },
    );

    test('no configured address: nothing is exempt', () async {
      await expectLater(
        fetcher(address: '').fetchBytes(_archiveLink),
        _fetchFails(PackageFetchFailure.privateAddress),
      );
      expect(h.connector.connected, isEmpty);
    });

    test('no development CA configured: the handshake fails', () async {
      dev.serve(_archiveLink, await archive());

      await expectLater(
        fetcher(caPem: '').fetchBytes(_archiveLink),
        _fetchFails(
          _on
              ? PackageFetchFailure.unavailable
              : PackageFetchFailure.privateAddress,
        ),
      );
      expect(dev.requests, isEmpty);
    });

    test('a listed name presenting a platform-CA certificate is refused: '
        'listed names trust the development CA alone', () async {
      // Fixtures mode lists librivox.org; the platform-CA world presents a
      // TEST ONLY CA leaf for it.
      h.resolver.answer('librivox.org', [_emulator]);
      h.connector.route = (_) => h.relay.port;
      h.ok('https://librivox.org/p.golpo', 'package');

      await expectLater(
        fetcher(fixtures: true).fetchBytes('https://librivox.org/p.golpo'),
        _fetchFails(
          _on
              ? PackageFetchFailure.unavailable
              : PackageFetchFailure.privateAddress,
        ),
      );
      expect(h.requestsTo('librivox.org'), isEmpty);
    });
  });

  group('hosts not on the list', () {
    test('an unlisted name at the configured address: refused', () async {
      h.resolver.answer('cdn.example.org', [_emulator]);

      await expectLater(
        fetcher().fetchBytes('https://cdn.example.org/p.golpo'),
        _fetchFails(PackageFetchFailure.privateAddress),
      );
      expect(h.connector.connected, isEmpty);
    });

    test('a public unlisted host with a development-CA certificate fails '
        'the handshake', () async {
      h.connector.route = (_) => dev.port; // dev leaf names cdn.example.org
      dev.serve('https://cdn.example.org/p.golpo', await archive());

      await expectLater(
        fetcher().fetchBytes('https://cdn.example.org/p.golpo'),
        _fetchFails(PackageFetchFailure.unavailable),
      );
      expect(dev.requests, isEmpty);
    });

    test('a public unlisted host with a platform certificate works as for '
        'any link', () async {
      final bytes = await archive();
      h.on('https://cdn.example.org/p.golpo', (r) {
        r.response.add(bytes);
        return r.response.close();
      });

      expect(
        await fetcher().fetchBytes('https://cdn.example.org/p.golpo'),
        bytes,
      );
    });
  });

  group('redirects from the mock store are checked per hop', () {
    test('to an unlisted name at the configured address: refused', () async {
      h.resolver.answer('cdn.example.org', [_emulator]);
      dev.redirect(_archiveLink, 'https://cdn.example.org/p.golpo');

      expect(
        await installArchive(_archiveLink),
        _refused(PackageFetchFailure.privateAddress),
      );
      expect(dev.urls, _on ? [_archiveLink] : isEmpty);
      await expectNoResidue(tmp, db, before);
    });

    test('to a public unlisted host with a development-CA certificate: '
        'refused', () async {
      h.connector.route = (_) => dev.port; // every hop reaches the dev leaf
      dev
        ..redirect(_archiveLink, 'https://cdn.example.org/p.golpo')
        ..serve('https://cdn.example.org/p.golpo', await archive());

      final outcome = await installArchive(_archiveLink);

      expect(
        outcome,
        _refused(
          _on
              ? PackageFetchFailure.unavailable
              : PackageFetchFailure.privateAddress,
        ),
      );
      expect(dev.urls, _on ? [_archiveLink] : isEmpty);
      await expectNoResidue(tmp, db, before);
    });

    test('to plain http: refused before it is contacted', () async {
      dev.redirect(_archiveLink, 'http://$_store/plugins/$_id.golpo');

      await expectLater(
        fetcher().fetchBytes(_archiveLink),
        _fetchFails(
          _on
              ? PackageFetchFailure.insecure
              : PackageFetchFailure.privateAddress,
        ),
      );
      expect(dev.urls, _on ? [_archiveLink] : isEmpty);
    });

    test('to the configured address as an IP literal: refused before it '
        'is contacted', () async {
      dev.redirect(_archiveLink, 'https://10.0.2.2/plugins/$_id.golpo');

      await expectLater(
        fetcher().fetchBytes(_archiveLink),
        _fetchFails(PackageFetchFailure.privateAddress),
      );
      expect(dev.urls, _on ? [_archiveLink] : isEmpty);
    });

    test('a loop on the mock store is refused', () async {
      const other = 'https://$_store/plugins/other.golpo';
      dev
        ..redirect(_archiveLink, other)
        ..redirect(other, _archiveLink);

      await expectLater(
        fetcher().fetchBytes(_archiveLink),
        _fetchFails(
          _on
              ? PackageFetchFailure.redirectNotFollowed
              : PackageFetchFailure.privateAddress,
        ),
      );
    });

    test('more than $packageMaxRedirects redirects are refused', () async {
      for (var i = 0; i <= packageMaxRedirects; i++) {
        dev.redirect(
          i == 0 ? _archiveLink : 'https://$_store/hop$i',
          'https://$_store/hop${i + 1}',
        );
      }
      dev.serve('https://$_store/hop${packageMaxRedirects + 1}', [1]);

      await expectLater(
        fetcher().fetchBytes(_archiveLink),
        _fetchFails(
          _on
              ? PackageFetchFailure.redirectNotFollowed
              : PackageFetchFailure.privateAddress,
        ),
      );
    });

    test('to the same listed name: followed', () async {
      const moved = 'https://$_store/plugins/v2/$_id.golpo';
      final bytes = await archive();
      dev
        ..redirect(_archiveLink, moved)
        ..serve(moved, bytes);

      final fetched = fetcher().fetchBytes(_archiveLink);

      if (_on) {
        expect(await fetched, bytes);
        expect(dev.urls, [_archiveLink, moved]);
      } else {
        await expectLater(
          fetched,
          _fetchFails(PackageFetchFailure.privateAddress),
        );
      }
    });
  });

  group('structure', () {
    late Directory lib;
    setUp(() {
      var dir = Directory.current.absolute;
      while (!File('${dir.path}/openspec/config.yaml').existsSync()) {
        final parent = dir.parent;
        if (parent.path == dir.path) fail('repository root not found');
        dir = parent;
      }
      lib = Directory('${dir.path}/packages/golpo_plugin_host/lib');
    });

    test('the fetcher only asks its clients for development hosts: it reads '
        'no define and builds no policy itself', () {
      final source = File('${lib.path}/src/install/package_fetch.dart')
          .readAsStringSync();
      expect(source, isNot(contains('golpoDevHosts')));
      expect(source, isNot(contains('DevHostPolicy')));
      expect(source, isNot(contains(devHostsMarker)));
      expect(_asks.allMatches(source), hasLength(1));
    });

    test('only host.fetch and the package fetcher ask for development '
        'hosts in shipped code', () {
      final askers = <String>[];
      final builders = <String>[];
      for (final f in lib.listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart')) continue;
        final rel = f.path.substring(lib.path.length + 1);
        if (rel.startsWith('src/testing/')) continue; // test support
        final text = f.readAsStringSync();
        if (text.contains('SecureHttpClient(')) builders.add(rel);
        if (_asks.hasMatch(text)) askers.add(rel);
      }
      expect(builders..sort(), [
        'src/enrichment/enrichment_cover_fetcher.dart',
        'src/install/package_fetch.dart',
        'src/install/repo_resolver.dart',
        'src/samples/sample_fetcher.dart',
        'src/services/host_services_directory.dart',
        'src/services/secure_http_client.dart',
      ]);
      expect(askers..sort(), [
        'src/install/package_fetch.dart',
        'src/services/host_services_directory.dart',
      ]);
    });
  });
}
