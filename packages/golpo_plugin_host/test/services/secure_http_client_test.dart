/// The secure HTTP client (task 3.3 of add-plugin-runtime; design D5;
/// plugin-host-api spec, "Allowlisted fetch" and "Fetch redirect and
/// address safety"). Hermetic: DNS is a fake, every connection goes to a
/// loopback TLS server with TEST ONLY certificates (see
/// `test/support/https_harness.dart`).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_bdd/performance_budget.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/src/install/crc32.dart';
import 'package:test/test.dart';

import '../support/https_harness.dart';

const _allow = ['example.org', 'api.example.org', 'cdn.example.org'];

Matcher _fails(SecureHttpFailure failure) => throwsA(
  isA<SecureHttpException>().having((e) => e.failure, 'failure', failure),
);

void main() {
  group('address classifier', _classifierTests);

  late HttpsHarness h;
  setUp(() async {
    h = await HttpsHarness.start();
    addTearDown(h.close);
  });

  Future<SecureHttpResponse> get(
    String url, {
    List<String> allow = _allow,
    String method = 'GET',
    Map<String, String> headers = const {},
    List<int>? body,
    HopHooks? hooks,
    int maxResponseBytes = fetchMaxResponseBytes,
    SecureHttpTimeouts timeouts = const SecureHttpTimeouts(),
    Future<void>? cancelled,
  }) => h
      .client(allow, timeouts: timeouts)
      .send(
        SecureHttpRequest(
          url,
          method: method,
          headers: headers,
          body: body,
          hooks: hooks,
          maxResponseBytes: maxResponseBytes,
          cancelled: cancelled,
        ),
      );

  Future<String> text(SecureHttpResponse r) async =>
      utf8.decode(await r.readBytes());

  group('allowed request', () {
    test('reaches the vetted address with SNI, Host and the body', () async {
      h.ok('https://example.org/api/feed', 'hello');
      final r = await get('https://example.org/api/feed?title=dracula');
      expect(r.statusCode, 200);
      expect(r.url, Uri.parse('https://example.org/api/feed?title=dracula'));
      expect(r.redirectCount, 0);
      expect(await text(r), 'hello');
      expect(r.bytesReceived, 5);
      expect(h.resolver.lookups, ['example.org']);
      expect(h.connector.connected, [publicAddress]);
      expect(h.connector.ports, [443]);
      expect(h.relay.sniNames, ['example.org']);
      final got = h.requests.single;
      expect(got.host, 'example.org');
      expect(got.header('accept-encoding'), 'gzip');
      expect(got.header('user-agent'), isNull);
      expect(got.header('connection'), 'close');
      await h.relay.allClosed;
    });

    test(
      'normalises case and the trailing dot before DNS, SNI and Host',
      () async {
        h.ok('https://example.org/', 'ok');
        final r = await get('https://EXAMPLE.org./');
        expect(await text(r), 'ok');
        expect(h.resolver.lookups, ['example.org']);
        expect(h.relay.sniNames, ['example.org']);
        expect(h.requests.single.host, 'example.org');
      },
    );

    test('a Unicode host is looked up as its A-label', () async {
      h.resolver.fallback = () => throw const SocketException('no (test)');
      await expectLater(
        get('https://bücher.example/', allow: ['xn--bcher-kva.example']),
        _fails(SecureHttpFailure.dnsFailed),
      );
      expect(h.resolver.lookups, ['xn--bcher-kva.example']);
    });

    test('explicit port 443 is the default port', () async {
      h.ok('https://example.org/', 'ok');
      expect(await text(await get('https://example.org:443/')), 'ok');
    });

    test('caller headers, User-Agent and a POST body are sent', () async {
      h.ok('https://api.example.org/p', 'ok');
      final r = await get(
        'https://api.example.org/p',
        method: 'post',
        headers: {
          'User-Agent': 'GolpoGutenberg/1.0 (+https://example.org/contact)',
          'Content-Type': 'application/json',
          'X-Custom': '  padded\tvalue  ',
        },
        body: utf8.encode('{"a":1}'),
      );
      await r.readBytes();
      final got = h.requests.single;
      expect(got.method, 'POST');
      expect(
        got.header('user-agent'),
        'GolpoGutenberg/1.0 (+https://example.org/contact)',
      );
      expect(got.header('x-custom'), 'padded\tvalue');
      expect(got.header('content-length'), '7');
      expect(utf8.decode(got.body), '{"a":1}');
    });
  });

  group('URL policy (no DNS lookup, no connection)', () {
    Future<void> refused(String url, SecureHttpFailure failure) async {
      await expectLater(get(url), _fails(failure), reason: url);
      expect(h.resolver.lookups, isEmpty, reason: url);
      expect(h.connector.connected, isEmpty, reason: url);
    }

    test('an undeclared domain', () async {
      await refused(
        'https://evil.example/collect?d=1',
        SecureHttpFailure.domainNotAllowed,
      );
      await refused(
        'https://sub.example.org/',
        SecureHttpFailure.domainNotAllowed,
      );
      await refused(
        'https://example.org.evil.example/',
        SecureHttpFailure.domainNotAllowed,
      );
      await refused(
        'https://example.org@evil.example/',
        SecureHttpFailure.domainNotAllowed,
      );
      await refused(
        'https://evil.example#@example.org/',
        SecureHttpFailure.domainNotAllowed,
      );
      await refused(
        'https://evil.example\\@example.org/',
        SecureHttpFailure.domainNotAllowed,
      );
    });

    test('every scheme but https is insecure-scheme', () async {
      for (final url in [
        'http://example.org/',
        'ws://example.org/',
        'wss://example.org/',
        'ftp://example.org/',
        'file:///etc/passwd',
        'data:text/plain,hi',
        'javascript:alert(1)',
        'example.org/path',
      ]) {
        await refused(url, SecureHttpFailure.insecureScheme);
      }
    });

    test('userinfo, other ports and unparseable text', () async {
      for (final url in [
        'https://user:pass@example.org/',
        'https://user@example.org/',
        'https://example.org:8443/',
        'https://example.org:80/',
        'https://example.org:0443x/',
        'https://exa mple.org/',
        'https://example.org/\npath',
        'https://example.org/\u0000',
        'https://',
        'https:example.org',
        'https://${'a' * (fetchMaxUrlLength)}.example.org/',
      ]) {
        await refused(url, SecureHttpFailure.domainNotAllowed);
      }
    });

    test('IP literals in every spelling never match', () async {
      for (final url in [
        'https://127.0.0.1/',
        'https://127.1/',
        'https://2130706433/',
        'https://0x7f.1/',
        'https://0x7F000001/',
        'https://0177.0.0.1/',
        'https://10.0.0.5/',
        'https://[::1]/',
        'https://[::ffff:127.0.0.1]/',
        'https://[::FFFF:7F00:1]/',
        'https://[64:ff9b::a00:5]/',
        'https://[fe80::1%25en0]/',
        'https://169.254.169.254/latest/meta-data/',
      ]) {
        await refused(url, SecureHttpFailure.domainNotAllowed);
      }
    });
  });

  group('DNS and address vetting', () {
    test('a private answer is refused before any connection', () async {
      h.resolver.answer('example.org', [InternetAddress('10.0.0.5')]);
      await expectLater(
        get('https://example.org/'),
        _fails(SecureHttpFailure.addressNotAllowed),
      );
      expect(h.connector.connected, isEmpty);
    });

    test('embedded private IPv4 addresses are refused', () async {
      for (final text in ['::ffff:127.0.0.1', '64:ff9b::a00:5', '::1', '::']) {
        h.resolver.answer('example.org', [InternetAddress(text)]);
        await expectLater(
          get('https://example.org/'),
          _fails(SecureHttpFailure.addressNotAllowed),
          reason: text,
        );
      }
      expect(h.connector.connected, isEmpty);
    });

    test('one private address among public ones fails the request', () async {
      h.resolver.answer('example.org', [
        publicAddress,
        otherPublicAddress,
        InternetAddress('192.168.1.1'),
      ]);
      await expectLater(
        get('https://example.org/'),
        _fails(SecureHttpFailure.addressNotAllowed),
      );
      expect(h.connector.connected, isEmpty);
    });

    test(
      'rebinding after the check cannot change the connected address',
      () async {
        h.ok('https://example.org/', 'ok');
        var calls = 0;
        h.resolver.answers['example.org'] = () =>
            calls++ == 0 ? [publicAddress] : [InternetAddress.loopbackIPv4];
        final r = await get('https://example.org/');
        expect(await text(r), 'ok');
        expect(h.resolver.lookups, ['example.org'], reason: 'resolved once');
        expect(h.connector.connected, [publicAddress]);
      },
    );

    test('every hop is resolved and vetted again', () async {
      h.redirect('https://example.org/a', 'https://example.org/b');
      var calls = 0;
      h.resolver.answers['example.org'] = () =>
          calls++ == 0 ? [publicAddress] : [InternetAddress('127.0.0.1')];
      await expectLater(
        get('https://example.org/a'),
        _fails(SecureHttpFailure.addressNotAllowed),
      );
      expect(h.resolver.lookups, ['example.org', 'example.org']);
      expect(h.connector.connected, [publicAddress]);
      expect(h.requests.map((r) => r.path), ['/a']);
    });

    test('a refusing address falls back to the next vetted one', () async {
      h.ok('https://example.org/', 'ok');
      h.resolver.answer('example.org', [otherPublicAddress, publicAddress]);
      h.connector.refused.add(otherPublicAddress);
      expect(await text(await get('https://example.org/')), 'ok');
      expect(h.connector.connected, [otherPublicAddress, publicAddress]);
    });

    test('no address connects: connect-failed', () async {
      h.connector.refused.add(publicAddress);
      await expectLater(
        get('https://example.org/'),
        _fails(SecureHttpFailure.connectFailed),
      );
    });

    test('lookup failures and empty answers: dns-failed', () async {
      h.resolver.answer('example.org', []);
      await expectLater(
        get('https://example.org/'),
        _fails(SecureHttpFailure.dnsFailed),
      );
      h.resolver.answers['example.org'] = () =>
          throw const SocketException('Failed host lookup (test)');
      await expectLater(
        get('https://example.org/'),
        _fails(SecureHttpFailure.dnsFailed),
      );
      expect(h.connector.connected, isEmpty);
    });

    test('a hanging lookup times out', () async {
      final never = Completer<List<InternetAddress>>();
      h.resolver.answers['example.org'] = () => throw StateError('unused');
      final resolver = _HangingResolver(never.future);
      final client = SecureHttpClient(
        allowlist: DomainAllowlist.parse(_allow),
        resolver: resolver,
        connector: h.connector,
        timeouts: const SecureHttpTimeouts(dns: Duration(milliseconds: 50)),
        trustedRootsForTesting: testCaContext(),
      );
      await expectLater(
        client.send(SecureHttpRequest('https://example.org/')),
        _fails(SecureHttpFailure.timeout),
      );
      expect(h.connector.connected, isEmpty);
    });
  });

  group('TLS', () {
    Future<HttpsHarness> withCertificate(String name) async {
      final other = await HttpsHarness.start(certificate: name);
      addTearDown(other.close);
      return other;
    }

    test('SNI is the host name of each hop, never the IP', () async {
      h.redirect('https://api.example.org/x', 'https://cdn.example.org/y');
      h.ok('https://cdn.example.org/y', 'ok');
      await (await get('https://api.example.org/x')).readBytes();
      expect(h.relay.sniNames, ['api.example.org', 'cdn.example.org']);
    });

    test('a certificate for another host is rejected', () async {
      final wrong = await withCertificate('wrong-host');
      await expectLater(
        wrong.client(_allow).send(SecureHttpRequest('https://example.org/')),
        _fails(SecureHttpFailure.tlsFailed),
      );
      expect(wrong.requests, isEmpty);
      await wrong.relay.allClosed;
    });

    test('a valid certificate is checked against the requested name', () async {
      // The example leaf covers example.org and example.net but not
      // www.example.com, which the allowlist does allow.
      await expectLater(
        get('https://www.example.com/', allow: ['www.example.com']),
        _fails(SecureHttpFailure.tlsFailed),
      );
      expect(h.requests, isEmpty);
    });

    test('expired and untrusted-issuer certificates are rejected', () async {
      for (final name in ['expired', 'untrusted']) {
        final other = await withCertificate(name);
        await expectLater(
          other.client(_allow).send(SecureHttpRequest('https://example.org/')),
          _fails(SecureHttpFailure.tlsFailed),
          reason: name,
        );
        expect(other.requests, isEmpty, reason: name);
      }
    });

    test('the TEST ONLY CA is not trusted by the platform roots', () async {
      await expectLater(
        h
            .client(_allow, trustTestCa: false)
            .send(SecureHttpRequest('https://example.org/')),
        _fails(SecureHttpFailure.tlsFailed),
      );
      expect(h.requests, isEmpty);
    });

    test('a server that never answers the handshake times out', () async {
      h.relay.upstreamPort = 0;
      await expectLater(
        get(
          'https://example.org/',
          timeouts: const SecureHttpTimeouts(
            connect: Duration(milliseconds: 200),
          ),
        ),
        _fails(SecureHttpFailure.timeout),
      );
      await h.relay.allClosed;
    });
  });

  group('redirects', () {
    test(
      'a redirect off the allowlist is blocked and never contacted',
      () async {
        h.redirect('https://example.org/start', 'https://tracker.example/');
        await expectLater(
          get('https://example.org/start'),
          _fails(SecureHttpFailure.domainNotAllowed),
        );
        expect(h.resolver.lookups, ['example.org']);
        expect(h.requestsTo('tracker.example'), isEmpty);
      },
    );

    test(
      'redirect targets failing the URL rules are domain-not-allowed',
      () async {
        for (final target in [
          'http://example.org/',
          'ws://example.org/',
          'file:///etc/passwd',
          'https://user@example.org/',
          'https://example.org:8443/',
          'https://127.0.0.1/',
          'https://[::1]/',
          'https://2130706433/',
          'https://localhost/',
          'https://exa mple.org/',
          'https://${'a' * fetchMaxUrlLength}.example.org/',
        ]) {
          h.redirect('https://example.org/r', target);
          await expectLater(
            get('https://example.org/r'),
            _fails(SecureHttpFailure.domainNotAllowed),
            reason: target,
          );
        }
        expect(h.resolver.lookups.toSet(), {'example.org'});
        expect(h.requests.map((r) => r.path).toSet(), {'/r'});
      },
    );

    test('a redirect to an allowlisted name with a private address', () async {
      h.redirect('https://example.org/r', 'https://cdn.example.org/x');
      h.resolver.answer('cdn.example.org', [
        InternetAddress('169.254.169.254'),
      ]);
      await expectLater(
        get('https://example.org/r'),
        _fails(SecureHttpFailure.addressNotAllowed),
      );
      expect(h.connector.connected, [publicAddress]);
    });

    test(
      'relative and scheme-relative locations resolve against the hop',
      () async {
        h.redirect('https://example.org/a/b', '../c?q=1');
        h.redirect('https://example.org/c', '//cdn.example.org/d#frag');
        h.redirect('https://cdn.example.org/d', '/e');
        h.ok('https://cdn.example.org/e', 'done');
        final r = await get('https://example.org/a/b');
        expect(await text(r), 'done');
        expect(r.url, Uri.parse('https://cdn.example.org/e'));
        expect(r.redirectCount, 3);
        expect(h.requests.map((r) => '${r.host}${r.path}'), [
          'example.org/a/b',
          'example.org/c',
          'cdn.example.org/d',
          'cdn.example.org/e',
        ]);
      },
    );

    test('five redirects are followed, a sixth fails', () async {
      for (var i = 0; i < 5; i++) {
        h.redirect('https://example.org/$i', '/${i + 1}');
      }
      h.ok('https://example.org/5', 'end');
      final r = await get('https://example.org/0');
      expect(r.redirectCount, 5);
      expect(await text(r), 'end');

      h.requests.clear();
      h.redirect('https://example.org/5', '/6');
      await expectLater(
        get('https://example.org/0'),
        _fails(SecureHttpFailure.tooManyRedirects),
      );
      expect(h.requests, hasLength(6));
    });

    test('a redirect loop ends at the limit', () async {
      h.redirect('https://example.org/loop', '/loop');
      await expectLater(
        get('https://example.org/loop'),
        _fails(SecureHttpFailure.tooManyRedirects),
      );
      expect(h.requests, hasLength(fetchMaxRedirects + 1));
      await h.relay.allClosed;
    });

    test(
      '303 turns POST and PUT into GET without body or content headers',
      () async {
        for (final method in ['POST', 'PUT', 'DELETE']) {
          h.requests.clear();
          h.redirect('https://example.org/form', '/done', status: 303);
          h.ok('https://example.org/done', 'ok');
          await (await get(
            'https://example.org/form',
            method: method,
            headers: {'content-type': 'text/plain', 'x-keep': '1'},
            body: utf8.encode('secret'),
          )).readBytes();
          final second = h.requests.last;
          expect(second.method, 'GET', reason: method);
          expect(second.body, isEmpty);
          expect(second.header('content-type'), isNull);
          expect(second.header('x-keep'), '1');
        }
      },
    );

    test('303 keeps HEAD', () async {
      h.redirect('https://example.org/h', '/done', status: 303);
      h.ok('https://example.org/done', 'ok');
      await (await get('https://example.org/h', method: 'HEAD')).readBytes();
      expect(h.requests.map((r) => r.method), ['HEAD', 'HEAD']);
    });

    test('301 and 302 turn only POST into GET', () async {
      for (final status in [301, 302]) {
        h.requests.clear();
        h.redirect('https://example.org/m', '/n', status: status);
        h.ok('https://example.org/n', 'ok');
        await (await get(
          'https://example.org/m',
          method: 'POST',
          body: [1],
        )).readBytes();
        expect(h.requests.last.method, 'GET');
        expect(h.requests.last.body, isEmpty);
        h.requests.clear();
        await (await get(
          'https://example.org/m',
          method: 'PUT',
          body: [1, 2],
        )).readBytes();
        expect(h.requests.last.method, 'PUT');
        expect(h.requests.last.body, [1, 2]);
      }
    });

    test('307 and 308 keep method and body', () async {
      for (final status in [307, 308]) {
        h.requests.clear();
        h.redirect('https://example.org/m', '/n', status: status);
        h.ok('https://example.org/n', 'ok');
        await (await get(
          'https://example.org/m',
          method: 'POST',
          headers: {'content-type': 'application/json'},
          body: utf8.encode('{}'),
        )).readBytes();
        expect(h.requests.last.method, 'POST');
        expect(utf8.decode(h.requests.last.body), '{}');
        expect(h.requests.last.header('content-type'), 'application/json');
      }
    });

    test('a body is never sent to another host: the redirect is the '
        'answer', () async {
      for (final (status, method) in [
        (307, 'POST'),
        (308, 'PUT'),
        (301, 'PUT'),
        (302, 'PATCH'),
      ]) {
        h.requests.clear();
        h.redirect(
          'https://api.example.org/m',
          'https://cdn.example.org/n',
          status: status,
        );
        h.ok('https://cdn.example.org/n', 'ok');
        final r = await get(
          'https://api.example.org/m',
          method: method,
          body: utf8.encode('refresh_token=TEST-KEY'),
        );
        expect(r.statusCode, status);
        expect(r.redirectCount, 0);
        expect(r.url, Uri.parse('https://api.example.org/m'));
        expect(r.headers['location'], ['https://cdn.example.org/n']);
        await r.readBytes();
        expect(h.requests.map((q) => q.host), ['api.example.org']);
      }
    });

    test('an empty body does not stop a redirect to another host', () async {
      h.redirect(
        'https://api.example.org/m',
        'https://cdn.example.org/n',
        status: 307,
      );
      h.ok('https://cdn.example.org/n', 'ok');
      final r = await get(
        'https://api.example.org/m',
        method: 'POST',
        body: [],
      );
      expect(r.statusCode, 200);
      await r.readBytes();
      expect(h.requests.last.method, 'POST');
      expect(h.requests.last.host, 'cdn.example.org');
    });

    test('credentials are dropped on a host change and stay dropped', () async {
      h.redirect(
        'https://api.example.org/file',
        'https://cdn.example.org/file',
      );
      h.redirect(
        'https://cdn.example.org/file',
        'https://api.example.org/back',
      );
      h.ok('https://api.example.org/back', 'ok');
      await (await get(
        'https://api.example.org/file',
        headers: {
          'Authorization': 'Bearer abc',
          'Cookie': 'session=1',
          'X-Api-Key': 'k',
          'Accept': 'text/plain',
        },
      )).readBytes();
      final [first, second, third] = h.requests;
      expect(first.header('authorization'), 'Bearer abc');
      expect(first.header('cookie'), 'session=1');
      expect(first.header('x-api-key'), 'k');
      for (final later in [second, third]) {
        expect(later.header('authorization'), isNull);
        expect(later.header('cookie'), isNull);
        expect(later.header('proxy-authorization'), isNull);
        expect(later.header('x-api-key'), isNull);
        expect(later.header('accept'), 'text/plain');
      }
    });

    test('credentials are kept on a same-host redirect', () async {
      h.redirect('https://example.org/a', 'https://EXAMPLE.org./b');
      h.ok('https://example.org/b', 'ok');
      await (await get(
        'https://example.org/a',
        headers: {'authorization': 'Bearer abc', 'cookie': 'a=b'},
      )).readBytes();
      expect(h.requests.last.header('authorization'), 'Bearer abc');
      expect(h.requests.last.header('cookie'), 'a=b');
    });

    test('statuses that are not followed are returned', () async {
      for (final status in [300, 304, 305, 306]) {
        h.redirect('https://example.org/s', '/elsewhere', status: status);
        final r = await get('https://example.org/s');
        expect(r.statusCode, status);
        expect(r.redirectCount, 0);
        await r.readBytes();
      }
      h.on('https://example.org/nolocation', (r) {
        r.response.statusCode = 302;
        return r.response.close();
      });
      expect((await get('https://example.org/nolocation')).statusCode, 302);
      expect(h.requests.where((r) => r.path == '/elsewhere'), isEmpty);
    });

    test('several Location headers fail and are never followed', () async {
      final server = await rawTlsServer((socket) {
        socket.write(
          'HTTP/1.1 302 Found\r\n'
          'Location: /a\r\n'
          'Location: https://cdn.example.org/b\r\n'
          'Content-Length: 0\r\n\r\n',
        );
      });
      addTearDown(server.close);
      h.relay.upstreamPort = server.port;
      await expectLater(
        get('https://example.org/two'),
        throwsA(
          isA<SecureHttpException>().having(
            (e) => e.failure,
            'failure',
            anyOf(
              SecureHttpFailure.protocolError,
              SecureHttpFailure.domainNotAllowed,
            ),
          ),
        ),
      );
      expect(h.resolver.lookups, ['example.org']);
      await h.relay.allClosed;
    });

    test(
      'hooks see every hop and their cookie survives a host change',
      () async {
        h.redirect('https://api.example.org/a', 'https://cdn.example.org/b');
        h.on('https://cdn.example.org/b', (r) {
          r.response.headers.add('set-cookie', 'x=1');
          r.response.write('ok');
          return r.response.close();
        });
        final hooks = _RecordingHooks();
        await (await get(
          'https://api.example.org/a',
          headers: {'cookie': 'caller=1'},
          hooks: hooks,
        )).readBytes();
        expect(hooks.asked, [
          Uri.parse('https://api.example.org/a'),
          Uri.parse('https://cdn.example.org/b'),
        ]);
        expect(hooks.statuses, [302, 200]);
        expect(hooks.setCookies.last, ['x=1']);
        expect(
          h.requests.first.header('cookie'),
          'caller=1; jar=api.example.org',
        );
        expect(h.requests.last.header('cookie'), 'jar=cdn.example.org');
      },
    );
  });

  group('header and method validation (refused before DNS)', () {
    Future<void> invalid({
      Map<String, String> headers = const {},
      String method = 'GET',
      List<int>? body,
    }) async {
      await expectLater(
        get(
          'https://example.org/',
          headers: headers,
          method: method,
          body: body,
        ),
        _fails(SecureHttpFailure.invalidRequest),
        reason: '$method $headers',
      );
      expect(h.resolver.lookups, isEmpty);
    }

    test('CR, LF, NUL and other controls in values', () async {
      for (final value in [
        'a\r\nX-Injected: 1',
        'a\nb',
        'a\rb',
        'a\u0000b',
        'a\u007fb',
        'a\u0085b',
        'caf\u00e9',
        'a\u2028b',
        '\u{1F600}',
      ]) {
        await invalid(headers: {'x-test': value});
      }
    });

    test('names that are not tokens', () async {
      for (final name in [
        '',
        'X Test',
        'X-Test:',
        'X-Test\r\nHost',
        'Höst',
        '(x)',
        'x"y',
      ]) {
        await invalid(headers: {name: 'v'});
      }
    });

    test('host-owned and proxy headers are refused, never merged', () async {
      for (final name in [
        'Host',
        'host',
        'Content-Length',
        'Transfer-Encoding',
        'Connection',
        'Keep-Alive',
        'Upgrade',
        'TE',
        'Trailer',
        'Expect',
        'Accept-Encoding',
        'Proxy-Authorization',
        'Proxy-Connection',
        'proxy-anything',
        'HTTP2-Settings',
      ]) {
        await invalid(headers: {name: 'evil.example'});
      }
    });

    test('duplicate names in different case', () async {
      await invalid(headers: {'Authorization': 'a', 'authorization': 'b'});
    });

    test('too many or too large headers', () async {
      await invalid(
        headers: {
          for (var i = 0; i <= fetchMaxRequestHeaders; i++) 'x-h$i': 'v',
        },
      );
      await invalid(headers: {'x-big': 'v' * (fetchMaxRequestHeaderBytes + 1)});
    });

    test(
      'methods outside the allowed set, and a body on GET or HEAD',
      () async {
        for (final method in [
          'CONNECT',
          'TRACE',
          'TRACK',
          'G ET',
          'GET\r\n',
          '',
        ]) {
          await invalid(method: method);
        }
        await invalid(body: [1]);
        await invalid(method: 'HEAD', body: [1]);
      },
    );

    test('hooks cannot add host-owned headers either', () async {
      await expectLater(
        get(
          'https://example.org/',
          hooks: _RecordingHooks(extra: {'Host': 'evil.example'}),
        ),
        _fails(SecureHttpFailure.invalidRequest),
      );
      expect(h.connector.connected, isEmpty);
    });

    test('invalid-request maps to plugin-fault', () {
      final error = SecureHttpException(
        SecureHttpFailure.invalidRequest,
        'detail with 10.0.0.5',
      ).toHostCallError();
      expect(error.code, 'plugin-fault');
      expect(error.reason, 'invalid-request');
      expect(error.message, isNot(contains('10.0.0.5')));
    });
  });

  group('response body', () {
    test('gzip is decoded and counted after decompression', () async {
      final plain = utf8.encode('x' * 100000);
      h.on('https://example.org/gz', (r) {
        r.response.headers.set('content-encoding', 'gzip');
        r.response.add(gzip.encode(plain));
        return r.response.close();
      });
      final r = await get('https://example.org/gz');
      expect(await r.readBytes(), plain);
      expect(r.bytesReceived, plain.length);
    });

    test('a decompression bomb is cut off near the limit', () async {
      const limit = 1024 * 1024;
      final bomb = gzip.encode(List<int>.filled(64 * 1024 * 1024, 0));
      h.on('https://example.org/bomb', (r) {
        r.response.headers.set('content-encoding', 'gzip');
        r.response.add(bomb);
        return r.response.close();
      });
      final r = await get('https://example.org/bomb', maxResponseBytes: limit);
      await expectLater(
        r.readBytes(),
        _fails(SecureHttpFailure.responseTooLarge),
      );
      expect(r.bytesReceived, lessThan(limit + 4096 * 1100));
      await h.relay.allClosed;
    });

    test('an oversized streamed body is cut off at the limit', () async {
      const limit = 64 * 1024;
      h.on('https://example.org/big', (r) async {
        for (var i = 0; i < 100; i++) {
          r.response.add(List<int>.filled(16 * 1024, 1));
          await r.response.flush();
        }
        await r.response.close();
      });
      final r = await get('https://example.org/big', maxResponseBytes: limit);
      await expectLater(
        r.readBytes(),
        _fails(SecureHttpFailure.responseTooLarge),
      );
      expect(r.bytesReceived, greaterThan(limit));
      await h.relay.allClosed;
    });

    test(
      'a declared Content-Length over the limit fails before reading',
      () async {
        h.on('https://example.org/declared', (r) {
          r.response.contentLength = 2000;
          r.response.add(List<int>.filled(2000, 1));
          return r.response.close();
        });
        await expectLater(
          get('https://example.org/declared', maxResponseBytes: 1000),
          _fails(SecureHttpFailure.responseTooLarge),
        );
        await h.relay.allClosed;
      },
    );

    test('HEAD with a large Content-Length is fine', () async {
      h.on('https://example.org/head', (r) {
        r.response.headers.set('content-length', '999999999');
        return r.response.close();
      });
      final r = await get(
        'https://example.org/head',
        method: 'HEAD',
        maxResponseBytes: 10,
      );
      expect(await r.readBytes(), isEmpty);
    });

    test('an unsupported content encoding is a protocol error', () async {
      h.on('https://example.org/br', (r) {
        r.response.headers.set('content-encoding', 'br');
        r.response.add([1, 2, 3]);
        return r.response.close();
      });
      await expectLater(
        get('https://example.org/br'),
        _fails(SecureHttpFailure.protocolError),
      );
    });

    test('a corrupt gzip body is a protocol error', () async {
      final data = gzip.encode(utf8.encode('hello world' * 100));
      for (var i = 20; i < data.length - 8; i++) {
        data[i] ^= 0x5A;
      }
      h.on('https://example.org/bad', (r) {
        r.response.headers.set('content-encoding', 'gzip');
        r.response.add(data);
        return r.response.close();
      });
      final r = await get('https://example.org/bad');
      await expectLater(r.readBytes(), _fails(SecureHttpFailure.protocolError));
      await h.relay.allClosed;
    });

    test('an oversized response head is refused', () async {
      h.on('https://example.org/headers', (r) {
        for (var i = 0; i < 80; i++) {
          r.response.headers.add('x-filler-$i', 'v' * 1000);
        }
        return r.response.close();
      });
      await expectLater(
        get('https://example.org/headers'),
        _fails(SecureHttpFailure.responseTooLarge),
      );
    });
  });

  group('gzip body integrity', () {
    final text = utf8.encode(
      List.generate(300, (i) => 'line $i of the book').join('\n'),
    );
    final whole = gzip.encode(text);
    var path = 0;

    /// Serves [body] as a gzip body (chunked) at a fresh path.
    String serve(List<int> body, {String encoding = 'gzip'}) {
      final url = 'https://example.org/gz${path++}';
      h.on(url, (r) {
        r.response.headers.set('content-encoding', encoding);
        r.response.add(body);
        return r.response.close();
      });
      return url;
    }

    Future<List<int>> fetch(String url) async => (await get(url)).readBytes();

    Future<void> refused(List<int> body, String why) async {
      await expectLater(
        fetch(serve(body)),
        _fails(SecureHttpFailure.protocolError),
        reason: why,
      );
    }

    test('a whole member is delivered intact (gzip and x-gzip)', () async {
      expect(await fetch(serve(whole)), text);
      expect(await fetch(serve(whole, encoding: 'x-gzip')), text);
      expect(await fetch(serve(gzip.encode(const []))), isEmpty);
    });

    test('a body cut anywhere is a protocol error, never a shorter body', () {
      // Every cut point: inside the 10-byte header, inside the deflate
      // data, at the start of the trailer (missing trailer) and inside it.
      return Future.forEach([
        for (var cut = 1; cut < whole.length; cut++) cut,
      ], (int cut) => refused(whole.sublist(0, cut), 'cut at $cut'));
    });

    test('a cut inside optional header fields is a protocol error', () async {
      final member = _withHeader(
        whole,
        extra: [1, 2, 3, 4],
        name: 'book.txt',
        comment: 'a comment',
        headerCrc: true,
      );
      for (final cut in [11, 13, 18, 22, 30, 33, 34, 35, 36]) {
        await refused(member.sublist(0, cut), 'cut at $cut');
      }
    });

    test('a wrong CRC-32 or ISIZE is a protocol error', () async {
      final crc = [...whole]..[whole.length - 8] ^= 1;
      final size = [...whole]..[whole.length - 4] ^= 1;
      await refused(crc, 'CRC-32');
      await refused(size, 'ISIZE');
    });

    test('data after the trailer is a protocol error', () async {
      for (final (i, extra) in [
        [0],
        [0x78],
        [0x1f],
        [0x1f, 0x8b],
        [0x1f, 0x8b, 8, 0],
        whole.sublist(whole.length - 8),
        List<int>.filled(5000, 0),
      ].indexed) {
        await refused([...whole, ...extra], 'extra data #$i');
      }
    });

    test('concatenated members are refused, not half read', () async {
      final second = gzip.encode(utf8.encode('the second member'));
      await refused([...whole, ...second], 'two members');
      await refused([...whole, ...whole], 'the same member twice');
      await refused([...second, ...whole], 'other order');
      final empty = gzip.encode(const []);
      await refused([...whole, ...empty], 'an empty member after');
      // The one case the trailer check alone lets through: earlier members
      // that decode to nothing, so nothing is lost. Whether it is refused
      // is up to the platform's zlib: macOS refuses it, the Linux Dart VM
      // decodes it. Both are safe (every trailer was verified and the
      // output is exactly the last member), so either outcome passes; what
      // is never allowed is any other body.
      final outcome = await fetch(serve([...empty, ...whole]))
          .then<Object>((b) => b, onError: (Object e) => e);
      if (outcome is SecureHttpException) {
        expect(outcome.failure, SecureHttpFailure.protocolError);
      } else {
        expect(outcome, text, reason: 'an empty member before');
      }
    });

    test('optional header fields are skipped and FHCRC is checked', () async {
      final full = _withHeader(
        whole,
        flags: 0x01,
        extra: List<int>.filled(300, 7),
        name: 'book.txt',
        comment: 'made by a test',
        headerCrc: true,
      );
      expect(await fetch(serve(full)), text);
      expect(await fetch(serve(_withHeader(whole, extra: const []))), text);
      final wrongCrc = [...full]..[full.length - whole.length + 9] ^= 1;
      await refused(wrongCrc, 'FHCRC mismatch');
    });

    test('a bad magic, method or reserved flag is refused', () async {
      await refused([...whole]..[0] = 0x1e, 'magic');
      await refused([...whole]..[2] = 7, 'method');
      for (final bit in [0x20, 0x40, 0x80]) {
        await refused([...whole]..[3] = bit, 'reserved flag $bit');
      }
    });

    test('a header over the limit is refused without its end', () async {
      final longName = _withHeader(
        whole,
        name: 'n' * (fetchMaxGzipHeaderBytes + 1),
      );
      await refused(longName, 'long FNAME');
      final longExtra = _withHeader(
        whole,
        extra: List<int>.filled(fetchMaxGzipHeaderBytes, 1),
      );
      await refused(longExtra, 'long FEXTRA');
      // A name that never ends is refused at the limit, while streaming.
      final endless = [
        ...whole.sublist(0, 3),
        0x08,
        ...whole.sublist(4, 10),
        ...List<int>.filled(fetchMaxGzipHeaderBytes * 4, 0x61),
      ];
      final r = await get(serve(endless));
      await expectLater(r.readBytes(), _fails(SecureHttpFailure.protocolError));
      expect(r.bytesReceived, 0);
    });

    test('an empty gzip body of unknown length is refused', () async {
      // dart:io's server would declare Content-Length: 0 for an empty body.
      final server = await rawTlsServer((socket) {
        socket.write(
          'HTTP/1.1 200 OK\r\nContent-Encoding: gzip\r\n'
          'Transfer-Encoding: chunked\r\n\r\n0\r\n\r\n',
        );
        unawaited(socket.close());
      });
      addTearDown(server.close);
      h.relay.upstreamPort = server.port;
      await expectLater(
        fetch('https://example.org/'),
        _fails(SecureHttpFailure.protocolError),
      );
    });

    test('responses without a body need no gzip member', () async {
      Future<void> bodiless(String name, int status, {String method = 'GET'}) {
        final url = 'https://example.org/none-$name';
        h.on(url, (r) {
          r.response
            ..statusCode = status
            ..headers.set('content-encoding', 'gzip');
          if (status == 200) r.response.contentLength = 0;
          return r.response.close();
        });
        return expectLater(
          get(url, method: method).then((r) => r.readBytes()),
          completion(isEmpty),
          reason: name,
        );
      }

      await bodiless('head', 200, method: 'HEAD');
      await bodiless('204', 204);
      await bodiless('304', 304);
      await bodiless('content-length-0', 200);
    });

    test('a large body still streams and is limited after decoding', () async {
      final big = List<int>.generate(3 << 20, (i) => (i * 7919 >> 3) & 0xFF);
      final packed = gzip.encode(big);
      final r = await get(serve(packed));
      var chunks = 0;
      final got = BytesBuilder(copy: false);
      await r.body.forEach((c) {
        chunks++;
        got.add(c);
      });
      expect(got.takeBytes(), big);
      expect(chunks, greaterThan(10));

      // Exactly at the limit passes; one byte over fails while decoding.
      final atLimit = await get(serve(packed), maxResponseBytes: big.length);
      expect((await atLimit.readBytes()).length, big.length);
      final over = await get(serve(packed), maxResponseBytes: big.length - 1);
      await expectLater(
        over.readBytes(),
        _fails(SecureHttpFailure.responseTooLarge),
      );
      expect(over.bytesReceived, lessThan(big.length + 1));
    });

    test('a bomb with a valid trailer is still stopped early', () async {
      const limit = 256 * 1024;
      final bomb = gzip.encode(List<int>.filled(32 << 20, 0));
      final r = await get(serve(bomb), maxResponseBytes: limit);
      final clock = Stopwatch()..start();
      await expectLater(
        r.readBytes(),
        _fails(SecureHttpFailure.responseTooLarge),
      );
      expect(r.bytesReceived, lessThan(limit + 4096 * 1100));
      expect(clock.elapsed, lessThan(budget(const Duration(seconds: 2))));
      await h.relay.allClosed;
    });
  });

  group('truncated bodies without gzip', () {
    Future<SecureHttpResponse> raw(String bytes) async {
      final server = await rawTlsServer((socket) {
        socket.write(bytes);
        unawaited(socket.close());
      });
      addTearDown(server.close);
      h.relay.upstreamPort = server.port;
      return get('https://example.org/');
    }

    test('a body shorter than its Content-Length', () async {
      final r = await raw(
        'HTTP/1.1 200 OK\r\nContent-Length: 100\r\n\r\nshort',
      );
      await expectLater(r.readBytes(), _fails(SecureHttpFailure.protocolError));
    });

    test('a chunked body without its last chunk', () async {
      final r = await raw(
        'HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n'
        '5\r\nhello\r\n',
      );
      await expectLater(r.readBytes(), _fails(SecureHttpFailure.protocolError));
    });

    test('a chunked body cut inside a chunk', () async {
      final r = await raw(
        'HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n'
        'a\r\nhello',
      );
      await expectLater(r.readBytes(), _fails(SecureHttpFailure.protocolError));
    });

    test('a whole chunked body is read', () async {
      final r = await raw(
        'HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n'
        '5\r\nhello\r\n0\r\n\r\n',
      );
      expect(utf8.decode(await r.readBytes()), 'hello');
    });

    test('a body without length or chunking ends at the close (it cannot '
        'be checked, as in HTTP/1.1 itself)', () async {
      final r = await raw('HTTP/1.1 200 OK\r\nConnection: close\r\n\r\nhello');
      expect(utf8.decode(await r.readBytes()), 'hello');
    });
  });

  group('timeouts', () {
    const short = Duration(milliseconds: 300);

    test('a server that never sends a head times out', () async {
      final never = Completer<void>();
      addTearDown(never.complete);
      h.on('https://example.org/slow', (r) => never.future);
      await expectLater(
        get(
          'https://example.org/slow',
          timeouts: const SecureHttpTimeouts(responseHead: short),
        ),
        _fails(SecureHttpFailure.timeout),
      );
      await h.relay.allClosed;
    });

    test('a head dripped byte by byte still times out (slow loris)', () async {
      final drip = <Timer>[];
      addTearDown(() {
        for (final t in drip) {
          t.cancel();
        }
      });
      final server = await rawTlsServer((socket) {
        socket.write('HTTP/1.1 200 OK\r\n');
        var i = 0;
        drip.add(
          Timer.periodic(const Duration(milliseconds: 20), (_) {
            try {
              socket.write('X-Drip-${i++}: 1\r\n');
            } on Object {
              // Client gone.
            }
          }),
        );
      });
      addTearDown(server.close);
      h.relay.upstreamPort = server.port;
      await expectLater(
        get(
          'https://example.org/',
          timeouts: const SecureHttpTimeouts(responseHead: short),
        ),
        _fails(SecureHttpFailure.timeout),
      );
      await h.relay.allClosed;
    });

    test('a stalled body times out', () async {
      await partialBody(h, [1, 2, 3]);
      final r = await get(
        'https://example.org/stall',
        timeouts: const SecureHttpTimeouts(idle: short),
      );
      final received = <int>[];
      await expectLater(
        r.body.forEach(received.addAll),
        _fails(SecureHttpFailure.timeout),
      );
      expect(received, [1, 2, 3]);
      await h.relay.allClosed;
    });

    test('a body nobody reads is aborted after the idle timeout', () async {
      final never = Completer<void>();
      addTearDown(never.complete);
      h.on('https://example.org/unread', (r) async {
        r.response.add([1]);
        await r.response.flush();
        await never.future;
      });
      final r = await get(
        'https://example.org/unread',
        timeouts: const SecureHttpTimeouts(idle: short),
      );
      await h.relay.allClosed;
      await expectLater(r.readBytes(), _fails(SecureHttpFailure.timeout));
    });
  });

  group('cancellation leaves no open socket', () {
    test('before the request starts', () async {
      await expectLater(
        get('https://example.org/', cancelled: Future.value()),
        _fails(SecureHttpFailure.aborted),
      );
      expect(h.connector.connected, isEmpty);
    });

    test('mid-connect, including a socket that arrives afterwards', () async {
      final gate = h.connector.gate = Completer<void>();
      final cancel = Completer<void>();
      final result = get('https://example.org/', cancelled: cancel.future);
      while (h.connector.connected.isEmpty) {
        await Future<void>.delayed(Duration.zero);
      }
      cancel.complete();
      await expectLater(result, _fails(SecureHttpFailure.aborted));
      expect(h.connector.cancels, 1);
      gate.complete();
      await h.relay.acceptedAtLeast(1);
      await h.relay.allClosed;
      expect(h.requests, isEmpty);
    });

    test('mid-handshake', () async {
      h.relay.upstreamPort = 0;
      final cancel = Completer<void>();
      final result = get('https://example.org/', cancelled: cancel.future);
      await h.relay.acceptedAtLeast(1);
      cancel.complete();
      await expectLater(result, _fails(SecureHttpFailure.aborted));
      await h.relay.allClosed;
    });

    test('mid-head', () async {
      final never = Completer<void>();
      addTearDown(never.complete);
      final cancel = Completer<void>();
      h.on('https://example.org/wait', (r) {
        cancel.complete();
        return never.future;
      });
      await expectLater(
        get('https://example.org/wait', cancelled: cancel.future),
        _fails(SecureHttpFailure.aborted),
      );
      await h.relay.allClosed;
    });

    test('mid-body', () async {
      await partialBody(h, [1, 2]);
      final cancel = Completer<void>();
      final r = await get('https://example.org/part', cancelled: cancel.future);
      final received = <int>[];
      final done = r.body.forEach((chunk) {
        received.addAll(chunk);
        if (!cancel.isCompleted) cancel.complete();
      });
      await expectLater(done, _fails(SecureHttpFailure.aborted));
      expect(received, [1, 2]);
      await h.relay.allClosed;
    });

    test(
      'abort() on the response, and cancelling the body subscription',
      () async {
        final never = Completer<void>();
        addTearDown(never.complete);
        h.on('https://example.org/part', (r) async {
          r.response.add([1]);
          await r.response.flush();
          await never.future;
        });
        final a = await get('https://example.org/part');
        a.abort();
        await expectLater(a.readBytes(), _fails(SecureHttpFailure.aborted));
        await h.relay.allClosed;

        final b = await get('https://example.org/part');
        final sub = b.body.listen(null);
        await h.relay.acceptedAtLeast(2);
        await sub.cancel();
        await h.relay.allClosed;
      },
    );

    test('cancelling after completion changes nothing', () async {
      h.ok('https://example.org/', 'ok');
      final cancel = Completer<void>();
      final r = await get('https://example.org/', cancelled: cancel.future);
      expect(await text(r), 'ok');
      cancel.complete();
      await h.relay.allClosed;
    });
  });

  group('errors delivered to plugins', () {
    test('use the spec reasons and never name an address', () {
      expect(
        {for (final f in SecureHttpFailure.values) f.reason},
        containsAll([
          'insecure-scheme',
          'domain-not-allowed',
          'address-not-allowed',
          'response-too-large',
        ]),
      );
      for (final f in SecureHttpFailure.values) {
        final e = SecureHttpException(
          f,
          'resolved to 10.0.0.5',
        ).toHostCallError();
        expect(e.reason, f.reason);
        expect(e.message, f.message);
        expect(e.message, isNot(matches(RegExp(r'\d+\.\d+\.\d+\.\d+|::'))));
        expect(
          e.code,
          f == SecureHttpFailure.invalidRequest ? 'plugin-fault' : 'network',
        );
      }
    });
  });
}

/// Points [h]'s relay at a raw TLS server that sends a head promising 100
/// bytes, then [bytes], then holds the connection open. (A `dart:io`
/// `HttpServer` buffers a small flushed chunk, so it cannot stall exactly.)
Future<void> partialBody(HttpsHarness h, List<int> bytes) async {
  final server = await rawTlsServer((socket) {
    socket
      ..write('HTTP/1.1 200 OK\r\nContent-Length: 100\r\n\r\n')
      ..add(bytes);
  });
  addTearDown(server.close);
  h.relay.upstreamPort = server.port;
}

/// [member] (a gzip member with a plain 10-byte header) with its header
/// replaced by one carrying [flags] and the given optional fields.
List<int> _withHeader(
  List<int> member, {
  int flags = 0,
  List<int>? extra,
  String? name,
  String? comment,
  bool headerCrc = false,
}) {
  final header = <int>[
    0x1f,
    0x8b,
    8,
    flags |
        (extra == null ? 0 : 0x04) |
        (name == null ? 0 : 0x08) |
        (comment == null ? 0 : 0x10) |
        (headerCrc ? 0x02 : 0),
    0,
    0,
    0,
    0,
    0,
    255,
  ];
  if (extra != null) {
    header.addAll([extra.length & 0xFF, extra.length >> 8, ...extra]);
  }
  if (name != null) header.addAll([...latin1.encode(name), 0]);
  if (comment != null) header.addAll([...latin1.encode(comment), 0]);
  if (headerCrc) {
    final crc = Crc32.of(header) & 0xFFFF;
    header.addAll([crc & 0xFF, crc >> 8]);
  }
  return [...header, ...member.sublist(10)];
}

final class _HangingResolver implements HostResolver {
  _HangingResolver(this._answer);

  final Future<List<InternetAddress>> _answer;

  @override
  Future<List<InternetAddress>> lookup(String host) => _answer;
}

final class _RecordingHooks implements HopHooks {
  _RecordingHooks({this.extra});

  final Map<String, String>? extra;
  final asked = <Uri>[];
  final statuses = <int>[];
  final setCookies = <List<String>?>[];

  @override
  Map<String, String> headersFor(Uri url) {
    asked.add(url);
    return extra ?? {'Cookie': 'jar=${url.host}'};
  }

  @override
  void onResponse(Uri url, int statusCode, Map<String, List<String>> headers) {
    statuses.add(statusCode);
    setCookies.add(headers['set-cookie']);
  }
}

/// `(address text, category)` for every blocked range at both edges, the
/// public addresses just outside them, and textual tricks.
const _table = <(String, AddressCategory)>[
  // 0.0.0.0/8
  ('0.0.0.0', AddressCategory.unspecified),
  ('0.255.255.255', AddressCategory.unspecified),
  ('1.0.0.0', AddressCategory.public),
  // 10.0.0.0/8
  ('9.255.255.255', AddressCategory.public),
  ('10.0.0.0', AddressCategory.private),
  ('10.0.0.5', AddressCategory.private),
  ('10.255.255.255', AddressCategory.private),
  ('11.0.0.0', AddressCategory.public),
  // 100.64.0.0/10
  ('100.63.255.255', AddressCategory.public),
  ('100.64.0.0', AddressCategory.sharedAddressSpace),
  ('100.127.255.255', AddressCategory.sharedAddressSpace),
  ('100.128.0.0', AddressCategory.public),
  // 127.0.0.0/8
  ('126.255.255.255', AddressCategory.public),
  ('127.0.0.0', AddressCategory.loopback),
  ('127.0.0.1', AddressCategory.loopback),
  ('127.255.255.255', AddressCategory.loopback),
  ('128.0.0.0', AddressCategory.public),
  // 169.254.0.0/16
  ('169.253.255.255', AddressCategory.public),
  ('169.254.0.0', AddressCategory.linkLocal),
  ('169.254.169.254', AddressCategory.linkLocal),
  ('169.254.255.255', AddressCategory.linkLocal),
  ('169.255.0.0', AddressCategory.public),
  // 172.16.0.0/12
  ('172.15.255.255', AddressCategory.public),
  ('172.16.0.0', AddressCategory.private),
  ('172.31.255.255', AddressCategory.private),
  ('172.32.0.0', AddressCategory.public),
  // 192.0.0.0/24 and 192.0.2.0/24
  ('191.255.255.255', AddressCategory.public),
  ('192.0.0.0', AddressCategory.reserved),
  ('192.0.0.255', AddressCategory.reserved),
  ('192.0.1.0', AddressCategory.public),
  ('192.0.2.0', AddressCategory.documentation),
  ('192.0.2.255', AddressCategory.documentation),
  ('192.0.3.0', AddressCategory.public),
  // 192.88.99.0/24
  ('192.88.98.255', AddressCategory.public),
  ('192.88.99.0', AddressCategory.reserved),
  ('192.88.99.255', AddressCategory.reserved),
  ('192.88.100.0', AddressCategory.public),
  // 192.168.0.0/16
  ('192.167.255.255', AddressCategory.public),
  ('192.168.0.0', AddressCategory.private),
  ('192.168.255.255', AddressCategory.private),
  ('192.169.0.0', AddressCategory.public),
  // 198.18.0.0/15
  ('198.17.255.255', AddressCategory.public),
  ('198.18.0.0', AddressCategory.benchmarking),
  ('198.19.255.255', AddressCategory.benchmarking),
  ('198.20.0.0', AddressCategory.public),
  // 198.51.100.0/24
  ('198.51.99.255', AddressCategory.public),
  ('198.51.100.0', AddressCategory.documentation),
  ('198.51.100.255', AddressCategory.documentation),
  ('198.51.101.0', AddressCategory.public),
  // 203.0.113.0/24
  ('203.0.112.255', AddressCategory.public),
  ('203.0.113.0', AddressCategory.documentation),
  ('203.0.113.255', AddressCategory.documentation),
  ('203.0.114.0', AddressCategory.public),
  // 224.0.0.0/4, 240.0.0.0/4, broadcast
  ('223.255.255.255', AddressCategory.public),
  ('224.0.0.0', AddressCategory.multicast),
  ('239.255.255.255', AddressCategory.multicast),
  ('240.0.0.0', AddressCategory.reserved),
  ('255.255.255.254', AddressCategory.reserved),
  ('255.255.255.255', AddressCategory.broadcast),
  ('8.8.8.8', AddressCategory.public),
  // IPv6 specials
  ('::', AddressCategory.unspecified),
  ('::1', AddressCategory.loopback),
  ('::2', AddressCategory.unspecified), // IPv4-compatible 0.0.0.2
  ('fe80::', AddressCategory.linkLocal),
  ('fe80::1', AddressCategory.linkLocal),
  ('febf:ffff:ffff:ffff:ffff:ffff:ffff:ffff', AddressCategory.linkLocal),
  ('fec0::1', AddressCategory.private),
  ('fbff:ffff:ffff:ffff:ffff:ffff:ffff:ffff', AddressCategory.reserved),
  ('fc00::', AddressCategory.private),
  ('fd12:3456::1', AddressCategory.private),
  ('fdff:ffff:ffff:ffff:ffff:ffff:ffff:ffff', AddressCategory.private),
  ('ff00::', AddressCategory.multicast),
  ('ff02::1', AddressCategory.multicast),
  ('ffff:ffff:ffff:ffff:ffff:ffff:ffff:ffff', AddressCategory.multicast),
  ('100::1', AddressCategory.reserved),
  ('5f00::1', AddressCategory.reserved),
  ('1fff:ffff:ffff:ffff:ffff:ffff:ffff:ffff', AddressCategory.reserved),
  ('2000::', AddressCategory.public),
  ('3fff:1000::', AddressCategory.public),
  ('3fff::1', AddressCategory.documentation),
  ('3fff:fff::', AddressCategory.documentation),
  ('4000::', AddressCategory.reserved),
  ('2001:db8::', AddressCategory.documentation),
  ('2001:db8:ffff:ffff:ffff:ffff:ffff:ffff', AddressCategory.documentation),
  ('2001:db7:ffff:ffff:ffff:ffff:ffff:ffff', AddressCategory.public),
  ('2001:db9::', AddressCategory.public),
  ('2001:2::1', AddressCategory.benchmarking),
  ('2001:2:1::1', AddressCategory.public),
  ('2001:10::1', AddressCategory.reserved),
  ('2001:20::1', AddressCategory.reserved),
  ('2001:30::1', AddressCategory.public),
  ('2606:4700:4700::1111', AddressCategory.public),
  // IPv4-mapped ::ffff:0:0/96 and IPv4-compatible ::/96
  ('::ffff:127.0.0.1', AddressCategory.loopback),
  ('::ffff:7f00:1', AddressCategory.loopback),
  ('::FFFF:7F00:0001', AddressCategory.loopback),
  ('::ffff:10.0.0.5', AddressCategory.private),
  ('::ffff:169.254.169.254', AddressCategory.linkLocal),
  ('::ffff:0.0.0.0', AddressCategory.unspecified),
  ('::ffff:8.8.8.8', AddressCategory.public),
  ('::127.0.0.1', AddressCategory.loopback),
  ('::10.1.2.3', AddressCategory.private),
  ('::8.8.8.8', AddressCategory.public),
  ('0:0:0:0:0:ffff:192.168.0.1', AddressCategory.private),
  ('::fffe:127.0.0.1', AddressCategory.reserved),
  // NAT64 64:ff9b::/96 and 64:ff9b:1::/48
  ('64:ff9b::a00:5', AddressCategory.private),
  ('64:ff9b::10.0.0.5', AddressCategory.private),
  ('64:ff9b::127.0.0.1', AddressCategory.loopback),
  ('64:FF9B::A9FE:A9FE', AddressCategory.linkLocal),
  ('64:ff9b::8.8.8.8', AddressCategory.public),
  ('64:ff9b:0:1::8.8.8.8', AddressCategory.reserved),
  ('64:ff9b:1::8.8.8.8', AddressCategory.public),
  ('64:ff9b:1::a00:5', AddressCategory.private),
  ('64:ff9b:1::', AddressCategory.unspecified),
  ('64:ff9b:1:808:8:800::', AddressCategory.public),
  ('64:ff9b:1:a00:5:800:808:808', AddressCategory.private),
  ('64:ff9b:1:808:8:808:808:808', AddressCategory.public),
  ('64:ff9b:2::8.8.8.8', AddressCategory.reserved),
  // 6to4 2002::/16
  ('2002:7f00:1::', AddressCategory.loopback),
  ('2002:a00:5::1', AddressCategory.private),
  ('2002:808:808::1', AddressCategory.public),
  // Teredo 2001::/32: server, then inverted client
  ('2001:0:a00:5::f7f7:f7f7', AddressCategory.private),
  ('2001:0:808:808::80ff:fffe', AddressCategory.loopback),
  ('2001:0:808:808::f7f7:f7f7', AddressCategory.public),
  // Text forms
  ('[::1]', AddressCategory.loopback),
  ('fe80::1%en0', AddressCategory.linkLocal),
  ('[fe80::1%25en0]', AddressCategory.linkLocal),
  ('2606:4700:4700::1111%eth0', AddressCategory.public),
  ('127.1', AddressCategory.reserved),
  ('2130706433', AddressCategory.reserved),
  ('0x7f.0.0.1', AddressCategory.reserved),
  ('0x7f000001', AddressCategory.reserved),
  ('0177.0.0.1', AddressCategory.reserved),
  ('017.0.0.1', AddressCategory.reserved),
  ('08.8.8.8', AddressCategory.reserved),
  ('8.8.8.8%eth0', AddressCategory.reserved),
  ('8.8.8.8 ', AddressCategory.reserved),
  ('8.8.8', AddressCategory.reserved),
  ('256.0.0.1', AddressCategory.reserved),
  ('example.org', AddressCategory.reserved),
  ('', AddressCategory.reserved),
  (':::1', AddressCategory.reserved),
];

void _classifierTests() {
  for (final (text, category) in _table) {
    test('$text is ${category.name}', () {
      expect(classifyAddressText(text), category);
    });
  }

  test('raw addresses classify without text', () {
    expect(
      classifyAddress(
        InternetAddress.fromRawAddress(
          Uint8List.fromList([
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0xff,
            0xff,
            127,
            0,
            0,
            1,
          ]),
        ),
      ),
      AddressCategory.loopback,
    );
    expect(isPublicAddress(InternetAddress('8.8.8.8')), isTrue);
    expect(isPublicAddress(InternetAddress('10.0.0.1')), isFalse);
    expect(
      isPublicAddress(
        InternetAddress('/tmp/x', type: InternetAddressType.unix),
      ),
      isFalse,
    );
  });
}
