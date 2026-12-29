// Development hosts in the secure HTTP client under `host.fetch`
// (add-reference-plugins design D9, task 4.14).
//
// Run twice: by default (no define: every build that is not a development
// build) and with the define, as
// `dart -DGOLPO_DEV_HOSTS=true test --compiler=source test/dev/dev_hosts_test.dart`
// (`dart test` has no -D option of its own; tools/test.sh does both). Every
// case states what it expects in both runs: without the define the
// development names are refused like any other host.
//
// Hermetic: DNS is a fake, connections go to loopback TLS servers with TEST
// ONLY certificates. The "development CA" here is the TEST ONLY untrusted
// CA; the "platform roots" are the TEST ONLY CA.
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/src/services/dev_hosts.dart';
import 'package:golpo_plugin_host/src/testing/test_certificates.dart';
import 'package:test/test.dart';

import '../support/https_harness.dart';

const _on = golpoDevHosts;
const _store = 'mock-store.golpo.test';
const _allow = [
  _store,
  'example.org',
  ...devFixtureHosts,
  '*.archive.org',
  '*.us.archive.org',
];

final _emulator = InternetAddress('10.0.2.2');
final _otherPrivate = InternetAddress('10.0.2.3');
final _lan = InternetAddress('192.168.1.20');
final _loopback = InternetAddress.loopbackIPv4;

Matcher _fails(SecureHttpFailure failure) => throwsA(
  isA<SecureHttpException>().having((e) => e.failure, 'failure', failure),
);

String get _devCaPem => utf8.decode(TestCertificates.instance.untrustedCaPem);

/// The repository root: the nearest ancestor holding `openspec/config.yaml`.
Directory _repoRoot() {
  var dir = Directory.current.absolute;
  while (!File('${dir.path}/openspec/config.yaml').existsSync()) {
    final parent = dir.parent;
    if (parent.path == dir.path) fail('repository root not found');
    dir = parent;
  }
  return dir;
}

/// A loopback HTTPS server presenting a leaf by the development CA for the
/// development names and `example.org`. `/hello` answers with the host;
/// `/go?to=<url>` redirects there.
Future<HttpServer> _devServer() async {
  final certs = TestCertificates.instance;
  final server = await HttpServer.bindSecure(
    InternetAddress.loopbackIPv4,
    0,
    SecurityContext()
      ..useCertificateChainBytes(
        certs.leafPem([
          _store,
          ...devFixtureHosts,
          'www.archive.org',
          'ia800.us.archive.org',
          'example.org',
        ], untrusted: true),
      )
      ..usePrivateKeyBytes(certs.leafKeyPem),
  );
  server.listen((request) async {
    await request.drain<void>();
    final to = request.uri.queryParameters['to'];
    if (request.uri.path == '/go' && to != null) {
      request.response
        ..statusCode = 302
        ..headers.set('location', to);
    } else {
      request.response.write('dev ${request.headers.host}');
    }
    await request.response.close();
  }, onError: (Object _) {});
  return server;
}

void main() {
  late HttpsHarness h; // the platform-CA world (TEST ONLY CA)
  late HttpServer dev; // the "mock store" (development CA)

  setUp(() async {
    h = await HttpsHarness.start();
    dev = await _devServer();
    // Every connection goes to the development server unless a test says
    // otherwise.
    h.connector.route = (_) => dev.port;
    addTearDown(() async {
      await dev.close(force: true);
      await h.close();
    });
  });

  SecureHttpClient client({
    List<String> allow = _allow,
    String address = '10.0.2.2',
    String? caPem,
    bool fixtures = false,
    bool developmentHosts = true,
  }) => SecureHttpClient(
    allowlist: DomainAllowlist.parse(allow, allowAnyHost: true),
    resolver: h.resolver,
    connector: h.connector,
    trustedRootsForTesting: testCaContext(),
    developmentHosts: developmentHosts,
    developmentHostsForTesting: DevHostOverrides(
      address: address,
      caPem: caPem ?? _devCaPem,
      fixtures: fixtures,
    ),
  );

  Future<String> body(SecureHttpResponse r) async =>
      utf8.decode(await r.readBytes());

  Future<SecureHttpResponse> get(SecureHttpClient c, String url) =>
      c.send(SecureHttpRequest(url));

  group('the build (${_on ? 'GOLPO_DEV_HOSTS=true' : 'no define'})', () {
    test('the constant is what the build says', () {
      expect(golpoDevHosts, const bool.fromEnvironment('GOLPO_DEV_HOSTS'));
    });

    test('the policy exists only with the define', () {
      final policy = DevHostPolicy.forBuild(
        DevHostOverrides(address: '10.0.2.2', caPem: _devCaPem),
      );
      if (_on) {
        expect(policy, isNotNull);
        expect(policy!.names, {_store});
        expect(policy.address, _emulator);
      } else {
        expect(policy, isNull);
      }
    });

    test('without overrides the build defines are used', () {
      final policy = DevHostPolicy.forBuild();
      if (!_on) {
        expect(policy, isNull);
        return;
      }
      expect(policy!.names, devHostNames(fixtures: golpoDevFixtures));
      expect(policy.address, parseDevHostAddress(golpoDevHostAddress));
    });
  });

  group('the name list is fixed', () {
    test('mock store only, plus the recorded names in fixtures mode', () {
      expect(devHostNames(fixtures: false), {_store});
      expect(devHostNames(fixtures: true), {
        _store,
        'librivox.org',
        'archive.org',
        'dn720001.ca.archive.org',
      });
    });

    test('no wildcard and nothing a caller can add', () {
      for (final name in devHostNames(fixtures: true)) {
        expect(name, isNot(contains('*')));
        expect(name, name.toLowerCase());
      }
      final policy = DevHostPolicy.forBuild(const DevHostOverrides());
      if (_on) {
        expect(() => policy!.names.add('evil.example'), throwsUnsupportedError);
      }
    });
  });

  group('the configured address', () {
    test('loopback and private literals are accepted', () {
      for (final text in [
        '10.0.2.2',
        '127.0.0.1',
        '192.168.1.20',
        '172.16.0.5',
        '::1',
        'fd00::5',
      ]) {
        expect(parseDevHostAddress(text), InternetAddress(text), reason: text);
      }
    });

    test('anything else exempts nothing', () {
      for (final text in [
        '',
        'mock-store.golpo.test',
        '8.8.8.8',
        '169.254.1.1',
        '100.64.0.1',
        '0.0.0.0',
        '224.0.0.1',
        '::ffff:10.0.2.2',
        '::10.0.2.2',
        '10.0.2',
      ]) {
        expect(parseDevHostAddress(text), isNull, reason: text);
      }
    });
  });

  group('listed name + configured address', () {
    test('emulator address: reaches the store over the development CA '
        '(refused without the define)', () async {
      h.resolver.answer(_store, [_emulator]);
      final r = get(client(), 'https://$_store/hello');
      if (_on) {
        final response = await r;
        expect(response.statusCode, 200);
        expect(await body(response), 'dev $_store');
        expect(h.connector.connected, [_emulator]);
        expect(h.connector.ports, [443]);
      } else {
        await expectLater(r, _fails(SecureHttpFailure.addressNotAllowed));
        expect(h.connector.connected, isEmpty);
      }
    });

    test('a Wi-Fi LAN address (physical tablet)', () async {
      h.resolver.answer(_store, [_lan]);
      final r = get(client(address: '192.168.1.20'), 'https://$_store/hello');
      if (_on) {
        expect((await r).statusCode, 200);
        expect(h.connector.connected, [_lan]);
      } else {
        await expectLater(r, _fails(SecureHttpFailure.addressNotAllowed));
      }
    });

    test('the simulator loopback address', () async {
      h.resolver.answer(_store, [_loopback]);
      final r = get(client(address: '127.0.0.1'), 'https://$_store/hello');
      if (_on) {
        expect((await r).statusCode, 200);
      } else {
        await expectLater(r, _fails(SecureHttpFailure.addressNotAllowed));
      }
    });

    test('no development CA configured: the handshake fails', () async {
      h.resolver.answer(_store, [_emulator]);
      await expectLater(
        get(client(caPem: ''), 'https://$_store/hello'),
        _fails(
          _on
              ? SecureHttpFailure.tlsFailed
              : SecureHttpFailure.addressNotAllowed,
        ),
      );
    });

    test('a listed name presenting a platform-CA certificate is refused: '
        'listed names trust the development CA alone', () async {
      // librivox.org is in the TEST ONLY CA's example leaf; fixtures mode
      // lists it, so only the development CA may vouch for it.
      h.connector.route = (_) => h.relay.port;
      h.resolver.answer('librivox.org', [_emulator]);
      await expectLater(
        get(client(fixtures: true), 'https://librivox.org/hello'),
        _fails(
          _on
              ? SecureHttpFailure.tlsFailed
              : SecureHttpFailure.addressNotAllowed,
        ),
      );
    });

    test('a client that did not ask for development hosts (cover fetcher, '
        'repository resolver) refuses as before', () async {
      h.resolver.answer(_store, [_emulator]);
      await expectLater(
        get(client(developmentHosts: false), 'https://$_store/hello'),
        _fails(SecureHttpFailure.addressNotAllowed),
      );
    });

    test('a listed name still needs the plugin allowlist', () async {
      h.resolver.answer(_store, [_emulator]);
      await expectLater(
        get(client(allow: ['example.org']), 'https://$_store/hello'),
        _fails(SecureHttpFailure.domainNotAllowed),
      );
      expect(h.resolver.lookups, isEmpty);
    });

    test('* alone never reaches the store', () async {
      h.resolver.answer(_store, [_emulator]);
      await expectLater(
        get(client(allow: ['*']), 'https://$_store/hello'),
        _fails(SecureHttpFailure.domainNotAllowed),
      );
      expect(h.resolver.lookups, isEmpty);
    });

    test('* alone gives a recorded name no exemption and no development CA, '
        'also as a redirect target', () async {
      h.resolver.answer('librivox.org', [_emulator]);
      await expectLater(
        get(client(allow: ['*'], fixtures: true), 'https://librivox.org/hello'),
        _fails(SecureHttpFailure.addressNotAllowed),
      );
      expect(h.connector.connected, isEmpty);
      // A public answer is verified against the platform roots, which do
      // not vouch for the development server.
      h.resolver.answer('librivox.org', [publicAddress]);
      await expectLater(
        get(client(allow: ['*'], fixtures: true), 'https://librivox.org/hello'),
        _fails(SecureHttpFailure.tlsFailed),
      );
    });

    test('* beside the named store: the store as before, nothing else at '
        'its address', () async {
      h.resolver
        ..answer(_store, [_emulator])
        ..answer('nas.example.net', [_emulator]);
      final c = client(allow: ['*', _store]);
      final r = get(c, 'https://$_store/hello');
      if (_on) {
        expect((await r).statusCode, 200);
      } else {
        await expectLater(r, _fails(SecureHttpFailure.addressNotAllowed));
      }
      await expectLater(
        get(c, 'https://nas.example.net/hello'),
        _fails(SecureHttpFailure.addressNotAllowed),
      );
    });

    test('port 443 only: the mock store port 8443 is refused', () async {
      h.resolver.answer(_store, [_emulator]);
      await expectLater(
        get(client(), 'https://$_store:8443/hello'),
        _fails(SecureHttpFailure.domainNotAllowed),
      );
      expect(h.resolver.lookups, isEmpty);
    });
  });

  group('listed name + another private address', () {
    for (final (label, answer) in [
      ('another private address', () => [_otherPrivate]),
      ('loopback while 10.0.2.2 is configured', () => [_loopback]),
      ('the configured address and another one', () => [_emulator, _lan]),
      ('a link-local address', () => [InternetAddress('169.254.10.2')]),
      (
        'the configured address as IPv4-mapped IPv6',
        () {
          return [InternetAddress('::ffff:10.0.2.2')];
        },
      ),
    ]) {
      test('$label: refused, nothing contacted', () async {
        h.resolver.answers[_store] = answer;
        final error = await get(client(), 'https://$_store/hello')
            .then<SecureHttpException?>(
              (_) => null,
              onError: (Object e) => e as SecureHttpException,
            );
        expect(error?.failure, SecureHttpFailure.addressNotAllowed);
        expect(h.connector.connected, isEmpty);
        if (_on) expect(error?.detail, contains(devHostsMarker));
      });
    }

    test('no configured address: nothing is exempt', () async {
      h.resolver.answer(_store, [_emulator]);
      await expectLater(
        get(client(address: ''), 'https://$_store/hello'),
        _fails(SecureHttpFailure.addressNotAllowed),
      );
    });

    test('the refusal reaching plugins names no address and no marker', () {
      final e = SecureHttpException(
        SecureHttpFailure.addressNotAllowed,
        '$devHostsMarker: detail',
      ).toHostCallError();
      expect(e.message, isNot(contains(devHostsMarker)));
    });
  });

  group('unlisted name + configured address', () {
    test('an allowlisted, unlisted name resolving to the configured '
        'address is refused', () async {
      h.resolver.answer('example.org', [_emulator]);
      await expectLater(
        get(client(), 'https://example.org/hello'),
        _fails(SecureHttpFailure.addressNotAllowed),
      );
      expect(h.connector.connected, isEmpty);
    });

    test('a recorded archive host that is not listed', () async {
      for (final host in ['www.archive.org', 'ia800.us.archive.org']) {
        h.resolver.answer(host, [_emulator]);
        await expectLater(
          get(client(fixtures: true), 'https://$host/hello'),
          _fails(SecureHttpFailure.addressNotAllowed),
          reason: host,
        );
      }
    });

    test('fixtures names are not listed outside fixtures mode', () async {
      h.resolver.answer('librivox.org', [_emulator]);
      await expectLater(
        get(client(), 'https://librivox.org/hello'),
        _fails(SecureHttpFailure.addressNotAllowed),
      );
    });

    test('fixtures mode: the recorded names reach the store', () async {
      for (final host in devFixtureHosts) {
        h.resolver.answer(host, [_emulator]);
        final r = get(client(fixtures: true), 'https://$host/hello');
        if (_on) {
          expect(await body(await r), 'dev $host', reason: host);
        } else {
          await expectLater(
            r,
            _fails(SecureHttpFailure.addressNotAllowed),
            reason: host,
          );
        }
      }
    });
  });

  group('the development CA is never trusted for another host', () {
    test('a public, unlisted host with a development-CA certificate fails '
        'the handshake', () async {
      h.resolver.answer('example.org', [publicAddress]);
      await expectLater(
        get(client(), 'https://example.org/hello'),
        _fails(SecureHttpFailure.tlsFailed),
      );
    });

    test('the same host with a platform certificate works', () async {
      h.connector.route = (_) => h.relay.port;
      h.ok('https://example.org/hello', 'platform');
      h.resolver.answer('example.org', [publicAddress]);
      expect(
        await body(await get(client(), 'https://example.org/hello')),
        'platform',
      );
    });
  });

  group('listed name over plain HTTP', () {
    test('refused before any lookup', () async {
      h.resolver.answer(_store, [_emulator]);
      await expectLater(
        get(client(), 'http://$_store/hello'),
        _fails(SecureHttpFailure.insecureScheme),
      );
      expect(h.resolver.lookups, isEmpty);
    });
  });

  group('redirects are checked per hop', () {
    test('listed name -> unlisted name at the configured address: refused '
        'at the second hop', () async {
      h.resolver
        ..answer(_store, [_emulator])
        ..answer('example.org', [_emulator]);
      await expectLater(
        get(client(), 'https://$_store/go?to=https://example.org/hello'),
        _fails(SecureHttpFailure.addressNotAllowed),
      );
      expect(h.resolver.lookups, _on ? [_store, 'example.org'] : [_store]);
      expect(h.connector.connected, _on ? [_emulator] : isEmpty);
    });

    test('listed name -> public unlisted host with a development-CA '
        'certificate: handshake refused', () async {
      h.resolver
        ..answer(_store, [_emulator])
        ..answer('example.org', [publicAddress]);
      await expectLater(
        get(client(), 'https://$_store/go?to=https://example.org/hello'),
        _fails(
          _on
              ? SecureHttpFailure.tlsFailed
              : SecureHttpFailure.addressNotAllowed,
        ),
      );
    });

    test('listed name -> host off the allowlist', () async {
      h.resolver.answer(_store, [_emulator]);
      await expectLater(
        get(client(), 'https://$_store/go?to=https://evil.example/x'),
        _fails(
          _on
              ? SecureHttpFailure.domainNotAllowed
              : SecureHttpFailure.addressNotAllowed,
        ),
      );
    });

    test('listed name -> plain HTTP on the same name', () async {
      h.resolver.answer(_store, [_emulator]);
      await expectLater(
        get(client(), 'https://$_store/go?to=http://$_store/hello'),
        _fails(
          _on
              ? SecureHttpFailure.domainNotAllowed
              : SecureHttpFailure.addressNotAllowed,
        ),
      );
    });

    test('listed name -> the same listed name', () async {
      h.resolver.answer(_store, [_emulator]);
      final r = get(client(), 'https://$_store/go?to=/hello');
      if (_on) {
        final response = await r;
        expect(response.redirectCount, 1);
        expect(await body(response), 'dev $_store');
      } else {
        await expectLater(r, _fails(SecureHttpFailure.addressNotAllowed));
      }
    });
  });

  group('structure (what the release guardrail relies on)', () {
    late Directory lib;
    setUp(
      () =>
          lib = Directory('${_repoRoot().path}/packages/golpo_plugin_host/lib'),
    );

    test('the marker is defined only in the development file', () {
      final holders = [
        for (final f in lib.listSync(recursive: true).whereType<File>())
          if (f.path.endsWith('.dart') &&
              f.readAsStringSync().contains(devHostsMarker))
            f.path.substring(lib.path.length + 1),
      ];
      expect(holders, ['src/services/dev_hosts.dart']);
    });

    test('the client reaches the development code only behind the '
        'constant', () {
      final source = File('${lib.path}/src/services/secure_http_client.dart')
          .readAsStringSync();
      // The policy is made in one place, after `if (!golpoDevHosts) return
      // null;`, and every use is guarded by `golpoDevHosts &&`.
      expect(
        RegExp(r'DevHostPolicy\.forBuild').allMatches(source),
        hasLength(1),
      );
      expect(
        source,
        contains(
          'if (!golpoDevHosts) return null;\n'
          '    if (!wanted) return null;\n'
          '    return DevHostPolicy.forBuild(overrides);',
        ),
      );
      expect(
        RegExp(r'golpoDevHosts && dev != null').allMatches(source),
        hasLength(2),
      );
    });

    test('no build target, script or CI job sets the define except the '
        'test run', () {
      final root = _repoRoot();
      final setters = <String>[];
      final candidates = [
        File('${root.path}/Makefile'),
        File('${root.path}/.github/workflows/ci.yml'),
        ...Directory('${root.path}/tools')
            .listSync(recursive: true)
            .whereType<File>()
            .where(
              (f) =>
                  !f.path.contains('/node_modules/') &&
                  (f.path.endsWith('.sh') ||
                      f.path.endsWith('.mk') ||
                      f.path.endsWith('.mjs')),
            ),
      ];
      for (final f in candidates) {
        if (!f.existsSync()) continue;
        if (RegExp(r'GOLPO_DEV_HOSTS=true').hasMatch(f.readAsStringSync())) {
          setters.add(f.path.substring(root.path.length + 1));
        }
      }
      // tools/test.sh: the test runs. tools/android/build-dev.sh: the one
      // development build, `make build-android-dev` (task 4.19; debug APK
      // only, used by no store, release or other target, which the app's
      // test/platform/downloads/android_dev_hosts_test.dart checks). It also
      // hands its defines to one other debug build, the test copy of
      // `make e2e-android TARGET=emulator` (add-reference-plugins task 6.4);
      // tools/e2e-android/test/run.test.mjs checks that no other build asks
      // for them and that a profile build is refused.
      expect(setters..sort(), ['tools/android/build-dev.sh', 'tools/test.sh']);
    });
  });
}
