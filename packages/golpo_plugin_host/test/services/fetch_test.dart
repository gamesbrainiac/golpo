/// `host.fetch` (task 3.4 of add-plugin-runtime; plugin-host-api spec,
/// "Allowlisted fetch", "Plugin-set User-Agent", "Fetch limits and
/// isolation"). Hermetic: DNS is a fake and every connection goes to a
/// loopback TLS server with TEST ONLY certificates (see
/// `test/support/https_harness.dart`). Waits are on events (requests seen
/// by the server, futures), never on fixed sleeps, except where the test is
/// about a short deadline.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/dart.dart';
import 'package:golpo_bdd/performance_budget.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/src/runtime/host_work.dart';
import 'package:test/test.dart';

import '../support/https_harness.dart';

const _allow = ['example.org', 'api.example.org', 'cdn.example.org'];
const _id = 'org.example.fetcher';

Matcher _rejects(String code, String reason) => throwsA(
  isA<HostCallError>()
      .having((e) => e.code, 'code', code)
      .having((e) => e.reason, 'reason', reason),
);

Matcher _network(String reason) => _rejects('network', reason);
Matcher _invalid() => _rejects('plugin-fault', 'invalid-request');

final class _Probe implements ConnectivityProbe {
  _Probe(this.online);
  bool online;
  Object? failure;
  var asked = 0;

  @override
  Future<bool> isOnline() async {
    asked++;
    final f = failure;
    if (f != null) throw f;
    return online;
  }
}

Future<void> _until(bool Function() done) async {
  final end = DateTime.now().add(const Duration(seconds: 10));
  while (!done()) {
    if (DateTime.now().isAfter(end)) throw StateError('condition not reached');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  late HttpsHarness h;
  late _Probe probe;
  late InMemorySecretRegistry secrets;

  setUp(() async {
    h = await HttpsHarness.start();
    addTearDown(h.close);
    probe = _Probe(true);
    secrets = InMemorySecretRegistry();
  });

  PluginFetchService service({
    Duration deadline = fetchDeadline,
    int? resultLimit,
    bool bridgeLimit = false,
    SecureHttpTimeouts timeouts = const SecureHttpTimeouts(),
    List<String> allow = _allow,
    HttpsHarness? world,
  }) => PluginFetchService(
    pluginId: _id,
    client: (world ?? h).client(allow, timeouts: timeouts),
    appVersion: '1.2.3',
    connectivity: probe,
    secrets: secrets,
    deadline: deadline,
    // The spec's 10 MB cap alone, unless a test is about the bridge.
    resultLimitBytes: bridgeLimit ? maxPluginValueBytes : resultLimit,
  );

  late PluginFetchService fetcher;
  setUp(() => fetcher = service());

  Future<Map<String, Object?>> call(
    Object? url, [
    Object? options,
    PluginFetchService? svc,
    HostCallCancellation? cancel,
  ]) =>
      (svc ?? fetcher).fetch([url, ?options], cancel ?? HostCallCancellation());

  group('response mapping', () {
    test('text is the default; status, headers and final url', () async {
      h.redirect('https://example.org/a', 'https://api.example.org/b');
      h.on('https://api.example.org/b', (r) {
        r.response
          ..headers.set('x-one', 'a')
          ..headers.add('x-many', 'b')
          ..headers.add('x-many', 'c')
          ..headers.add('set-cookie', 'sid=abc; Path=/')
          ..write('héllo');
        return r.response.close();
      });
      final r = await call('https://example.org/a');
      expect(r['status'], 200);
      expect(r['url'], 'https://api.example.org/b');
      expect(r['body'], 'héllo');
      final headers = r['headers']! as Map<String, String>;
      expect(headers['x-one'], 'a');
      expect(headers['x-many'], 'b, c');
      expect(headers.keys.every((k) => k == k.toLowerCase()), isTrue);
      expect(headers.containsKey('set-cookie'), isFalse);
      expect(jsonEncode(r), isNot(contains('sid=abc')));
    });

    test('json parses the body', () async {
      h.ok('https://example.org/j', '{"a":[1,2,{"b":null}],"c":"d"}');
      final r = await call('https://example.org/j', {'responseType': 'json'});
      expect(r['body'], {
        'a': [
          1,
          2,
          {'b': null},
        ],
        'c': 'd',
      });
    });

    test('a large body gives the plugin the same result, made in another '
        'isolate', () async {
      addTearDown(() => onOffUiWorkForTesting = null);
      final names = <String>[];
      onOffUiWorkForTesting = names.add;
      final text = jsonEncode({
        'items': [for (var i = 0; i < 2000; i++) 'entry $i é'],
      });
      h
        ..ok('https://example.org/large', text)
        ..ok('https://example.org/bad', '$text]')
        ..ok('https://example.org/small', '{}');
      Future<Object?> bridged(String path, String type) =>
          fetcher.fetchForBridge([
            'https://example.org/$path',
            {'responseType': type},
          ], HostCallCancellation());
      for (final type in ['text', 'json', 'bytes']) {
        final direct = await call('https://example.org/large', {
          'responseType': type,
        });
        final result = (await bridged('large', type))! as EncodedHostResult;
        final value = (jsonDecode(result.json) as List).single as Map;
        expect(value['body'], direct['body'], reason: type);
        expect(value['status'], 200);
        expect(value['url'], 'https://example.org/large');
      }
      expect(names, hasLength(3));
      expect(names, everyElement(endsWith('(host work)')));
      await expectLater(bridged('bad', 'json'), _network('invalid-json'));
      names.clear();
      expect(await bridged('small', 'json'), isA<Map<String, Object?>>());
      expect(names, isEmpty);
      expect(fetcher.inFlight, 0);
    });

    test(
      'a cookie header of very many pairs registers the last ones',
      () async {
        h.ok('https://example.org/a', 'ok');
        final cookie = [
          for (var i = 0; i < maxRedactedSecretsPerPlugin + 40; i++)
            'n$i=secret-value-$i',
        ].join('; ');
        await call('https://example.org/a', {
          'headers': {'Cookie': cookie},
        });
        final redactor = SecretRedactor(secrets);
        const last = 'secret-value-${maxRedactedSecretsPerPlugin + 39}';
        expect(redactor.redactText(_id, 'x $last y'), isNot(contains(last)));
      },
    );

    test('bytes are standard base64', () async {
      final data = [for (var i = 0; i < 256; i++) i];
      h.on('https://example.org/b', (r) {
        r.response.add(data);
        return r.response.close();
      });
      final r = await call('https://example.org/b', {'responseType': 'bytes'});
      expect(base64.decode(r['body']! as String), data);
    });

    test('error statuses are returned, not thrown', () async {
      for (final status in [301, 304, 404, 500, 503]) {
        h.on('https://example.org/s$status', (r) {
          r.response
            ..statusCode = status
            ..write('body $status');
          return r.response.close();
        });
        final r = await call('https://example.org/s$status');
        expect(r['status'], status);
      }
    });

    test(
      'text honours latin1, replaces malformed UTF-8, drops a BOM',
      () async {
        h.on('https://example.org/l1', (r) {
          r.response.headers.set(
            'content-type',
            'text/plain; charset=ISO-8859-1',
          );
          r.response.add([0x63, 0x61, 0x66, 0xE9]);
          return r.response.close();
        });
        h.on('https://example.org/bad', (r) {
          r.response.add([0x61, 0xFF, 0x62]);
          return r.response.close();
        });
        h.on('https://example.org/bom', (r) {
          r.response.add([0xEF, 0xBB, 0xBF, 0x68, 0x69]);
          return r.response.close();
        });
        expect((await call('https://example.org/l1'))['body'], 'café');
        expect((await call('https://example.org/bad'))['body'], 'a�b');
        expect((await call('https://example.org/bom'))['body'], 'hi');
      },
    );

    test('invalid JSON and invalid UTF-8 are invalid-json', () async {
      h.ok('https://example.org/x', '{"a":');
      h.on('https://example.org/u', (r) {
        r.response.add([0x22, 0xFF, 0x22]);
        return r.response.close();
      });
      h.ok('https://example.org/e', '');
      for (final p in ['x', 'u', 'e']) {
        await expectLater(
          call('https://example.org/$p', {'responseType': 'json'}),
          _network('invalid-json'),
        );
      }
    });

    test('an empty HEAD or 204 body is null JSON', () async {
      h.on('https://example.org/n', (r) {
        r.response.statusCode = 204;
        return r.response.close();
      });
      final r = await call('https://example.org/n', {'responseType': 'json'});
      expect(r['status'], 204);
      expect(r['body'], isNull);
      h.ok('https://example.org/h', '');
      final head = await call('https://example.org/h', {
        'method': 'head',
        'responseType': 'json',
      });
      expect(head['body'], isNull);
    });

    test(
      'JSON beyond the bridge structure limits is response-too-large',
      () async {
        // Result object + body = 2 levels, so 31 nested arrays are the most.
        String nested(int n) => '${'[' * n}${']' * n}';
        h.ok('https://example.org/ok', nested(maxPluginValueDepth - 1));
        h.ok('https://example.org/deep', nested(maxPluginValueDepth));
        h.ok(
          'https://example.org/many',
          jsonEncode(List.filled(maxPluginValueItems + 1, 0)),
        );
        h.ok(
          'https://example.org/limit',
          jsonEncode(List.filled(maxPluginValueItems, 0)),
        );
        const json = {'responseType': 'json'};
        expect((await call('https://example.org/ok', json))['status'], 200);
        expect((await call('https://example.org/limit', json))['status'], 200);
        await expectLater(
          call('https://example.org/deep', json),
          _network('response-too-large'),
        );
        await expectLater(
          call('https://example.org/many', json),
          _network('response-too-large'),
        );
      },
    );

    test('a hostile 5 MB nesting does not crash the host', () async {
      h.ok('https://example.org/n', '[' * (2 * 1024 * 1024));
      await expectLater(
        call('https://example.org/n', {'responseType': 'json'}),
        throwsA(isA<HostCallError>()),
      );
    });
  });

  group('argument validation', () {
    final bad = <String, List<Object?>>{
      'no arguments': [],
      'three arguments': ['https://example.org/', null, null],
      'URL is not a string': [42],
      'options is an array': ['https://example.org/', <Object?>[]],
      'options is a string': ['https://example.org/', 'GET'],
      'unknown option': [
        'https://example.org/',
        {'header': <String, String>{}},
      ],
      'method is a number': [
        'https://example.org/',
        {'method': 1},
      ],
      'method TRACE': [
        'https://example.org/',
        {'method': 'TRACE'},
      ],
      'method CONNECT': [
        'https://example.org/',
        {'method': 'connect'},
      ],
      'headers is an array': [
        'https://example.org/',
        {'headers': <Object?>[]},
      ],
      'header value is a number': [
        'https://example.org/',
        {
          'headers': {'x-a': 1},
        },
      ],
      'header value is an array': [
        'https://example.org/',
        {
          'headers': {
            'x-a': ['a'],
          },
        },
      ],
      'header names differ by case only': [
        'https://example.org/',
        {
          'headers': {'x-a': '1', 'X-A': '2'},
        },
      ],
      'header with a line break': [
        'https://example.org/',
        {
          'headers': {'x-a': 'a\r\nx-b: c'},
        },
      ],
      'header name is not a token': [
        'https://example.org/',
        {
          'headers': {'x a': '1'},
        },
      ],
      'too many headers': [
        'https://example.org/',
        {
          'headers': {
            for (var i = 0; i <= fetchMaxRequestHeaders; i++) 'x-$i': 'v',
          },
        },
      ],
      'body is a number': [
        'https://example.org/',
        {'method': 'POST', 'body': 5},
      ],
      'body is an array': [
        'https://example.org/',
        {
          'method': 'POST',
          'body': [1, 2],
        },
      ],
      'body object without base64': [
        'https://example.org/',
        {
          'method': 'POST',
          'body': {'text': 'x'},
        },
      ],
      'body object with extra keys': [
        'https://example.org/',
        {
          'method': 'POST',
          'body': {'base64': 'AA==', 'x': 1},
        },
      ],
      'body is not base64': [
        'https://example.org/',
        {
          'method': 'POST',
          'body': {'base64': '***'},
        },
      ],
      'a body on GET': [
        'https://example.org/',
        {'body': 'x'},
      ],
      'responseType is unknown': [
        'https://example.org/',
        {'responseType': 'blob'},
      ],
      'responseType is not a string': [
        'https://example.org/',
        {'responseType': 1},
      ],
    };
    for (final MapEntry(:key, :value) in bad.entries) {
      test('refused: $key', () async {
        await expectLater(
          fetcher.fetch(value, HostCallCancellation()),
          _invalid(),
        );
        expect(h.resolver.lookups, isEmpty);
        expect(h.requests, isEmpty);
        expect(fetcher.inFlight, 0);
      });
    }

    test('null options and null members count as absent', () async {
      h.ok('https://example.org/', 'x');
      final r = await fetcher.fetch([
        'https://example.org/',
        {'method': null, 'headers': null, 'body': null, 'responseType': null},
      ], HostCallCancellation());
      expect(r['body'], 'x');
    });
  });

  group('allowlist and addresses (through the client)', () {
    test('undeclared domain: no DNS, no connection', () async {
      await expectLater(
        call('https://evil.example/collect?d=1'),
        _network('domain-not-allowed'),
      );
      expect(h.resolver.lookups, isEmpty);
      expect(h.connector.connected, isEmpty);
    });

    test('plain HTTP', () async {
      await expectLater(
        call('http://example.org/'),
        _network('insecure-scheme'),
      );
      expect(h.resolver.lookups, isEmpty);
    });
  });

  group('request headers', () {
    ReceivedRequest only() => h.requests.single;

    test('forbidden headers are stripped, the rest pass', () async {
      h.ok('https://example.org/', 'ok');
      await call('https://example.org/', {
        'headers': {
          'Host': 'evil.example',
          'Connection': 'upgrade',
          'Keep-Alive': 'timeout=5',
          'Upgrade': 'websocket',
          'TE': 'trailers',
          'Trailer': 'x',
          'Transfer-Encoding': 'chunked',
          'Content-Length': '99',
          'Expect': '100-continue',
          'Accept-Encoding': 'br',
          'HTTP2-Settings': 'AAMAAABk',
          'Proxy-Authorization': 'Basic abc',
          'Proxy-Connection': 'keep-alive',
          'X-Custom': 'kept',
          'Accept': 'application/json',
        },
      });
      final r = only();
      expect(r.host, 'example.org');
      expect(r.header('x-custom'), 'kept');
      expect(r.header('accept'), 'application/json');
      for (final name in [
        'upgrade',
        'te',
        'trailer',
        'expect',
        'http2-settings',
        'proxy-authorization',
        'proxy-connection',
        'keep-alive',
      ]) {
        expect(r.headers.containsKey(name), isFalse, reason: name);
      }
      expect(r.header('accept-encoding'), 'gzip');
    });

    test('the default User-Agent', () async {
      h.ok('https://example.org/', 'ok');
      await call('https://example.org/');
      expect(only().header('user-agent'), 'Golpo/1.2.3 (plugin $_id)');
    });

    test('a plugin User-Agent passes unchanged', () async {
      h.ok('https://example.org/', 'ok');
      const ua = 'GolpoGutenberg/1.0 (+https://example.org/contact)';
      await call('https://example.org/', {
        'headers': {'user-agent': ua},
      });
      expect(only().header('user-agent'), ua);
    });

    test('other User-Agent values fall back to the default', () async {
      h.ok('https://example.org/', 'ok');
      final values = [
        'bad\x01agent',
        'tab\there',
        'café',
        '',
        'a' * (fetchMaxUserAgentChars + 1),
      ];
      for (final v in values) {
        await call('https://example.org/', {
          'headers': {'User-Agent': v},
        });
      }
      expect(h.requests, hasLength(values.length));
      for (final r in h.requests) {
        expect(r.header('user-agent'), 'Golpo/1.2.3 (plugin $_id)');
      }
    });

    test('a 256 character User-Agent is still passed', () async {
      h.ok('https://example.org/', 'ok');
      final ua = 'a' * fetchMaxUserAgentChars;
      await call('https://example.org/', {
        'headers': {'USER-AGENT': ua},
      });
      expect(only().header('user-agent'), ua);
    });

    test('a string body and a binary body', () async {
      h.ok('https://example.org/', 'ok');
      await call('https://example.org/', {'method': 'post', 'body': 'héllo'});
      await call('https://example.org/', {
        'method': 'PUT',
        'body': {
          'base64': base64.encode([0, 255, 1, 2]),
        },
      });
      expect(h.requests[0].method, 'POST');
      expect(utf8.decode(h.requests[0].body), 'héllo');
      expect(h.requests[1].method, 'PUT');
      expect(h.requests[1].body, [0, 255, 1, 2]);
    });

    test('Authorization and Cookie values are registered as secrets', () async {
      h.ok('https://example.org/', 'ok');
      await call('https://example.org/', {
        'headers': {
          'Authorization': 'Bearer tok-1234567890',
          'Cookie': 'sid=cookievalue-abcdef; other=second-value-xyz',
          'Proxy-Authorization': 'Basic proxy-secret-123',
        },
      });
      expect(only().header('cookie'), contains('cookievalue-abcdef'));
      final redactor = SecretRedactor(secrets);
      String shown(String message) => redactor
          .redact(
            PluginLogEntry(
              pluginId: _id,
              time: DateTime.utc(2026),
              level: PluginLogLevel.info,
              message: message,
            ),
          )
          .message;
      for (final secret in [
        'tok-1234567890',
        'Bearer tok-1234567890',
        'cookievalue-abcdef',
        'second-value-xyz',
        'proxy-secret-123',
      ]) {
        expect(shown('logged $secret here'), isNot(contains(secret)));
        expect(shown('logged $secret here'), contains(redactionMarker));
      }
      // Another plugin's secrets never apply.
      expect(secrets.matcherFor('other.plugin'), same(SecretMatcher.empty));
    });
  });

  group('response size', () {
    Future<void> serve(String path, int bytes, {bool declare = false}) async {
      h.on('https://example.org/$path', (r) async {
        if (declare) r.response.contentLength = bytes;
        final chunk = Uint8List(64 * 1024);
        var left = bytes;
        while (left > 0) {
          final n = left < chunk.length ? left : chunk.length;
          r.response.add(Uint8List.sublistView(chunk, 0, n));
          left -= n;
          await r.response.flush();
        }
        await r.response.close();
      });
    }

    test('exactly 10 MB passes and one byte more is cut off', () async {
      await serve('exact', fetchMaxResponseBytes);
      await serve('over', fetchMaxResponseBytes + 1);
      final ok = await call('https://example.org/exact', {
        'responseType': 'bytes',
      });
      expect(base64.decode(ok['body']! as String), hasLength(10 << 20));
      await expectLater(
        call('https://example.org/over', {'responseType': 'bytes'}),
        _network('response-too-large'),
      );
    });

    test('a declared size over 10 MB fails before reading', () async {
      var written = 0;
      h.on('https://example.org/decl', (r) async {
        r.response.contentLength = fetchMaxResponseBytes + 1;
        r.response.add(Uint8List(1024));
        written += 1024;
        await r.response.flush();
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await r.response.close();
      });
      await expectLater(
        call('https://example.org/decl'),
        _network('response-too-large'),
      );
      expect(written, lessThanOrEqualTo(1024));
    });

    test('a 50 MB stream is cut off at 10 MB', () async {
      var sent = 0;
      h.on('https://example.org/big', (r) async {
        final chunk = Uint8List(256 * 1024);
        for (var i = 0; i < 200; i++) {
          r.response.add(chunk);
          sent += chunk.length;
          await r.response.flush();
        }
        await r.response.close();
      });
      await expectLater(
        call('https://example.org/big'),
        _network('response-too-large'),
      );
      expect(sent, lessThan(50 << 20));
      await h.relay.allClosed;
    });

    test(
      'with the bridge limit, a body that cannot cross is refused',
      () async {
        final svc = service(bridgeLimit: true);
        await serve('mid', 3 << 20);
        await serve('small', 1 << 20);
        h.ok('https://example.org/esc', '\u0001' * (400 * 1024));
        await expectLater(
          call('https://example.org/mid', {'responseType': 'bytes'}, svc),
          _network('response-too-large'),
        );
        // 400 KiB of control characters is 2.4 MB of JSON escapes.
        await expectLater(
          call('https://example.org/esc', null, svc),
          _network('response-too-large'),
        );
        // 1 MiB of zero bytes is 1.4 MiB of base64: crosses.
        final ok = await call('https://example.org/small', {
          'responseType': 'bytes',
        }, svc);
        expect((ok['body']! as String).length, greaterThan(1 << 20));
      },
    );
  });

  group('error mapping', () {
    test('every client failure reaches the plugin with its reason', () async {
      // Redirect loop.
      h.redirect('https://example.org/loop', 'https://example.org/loop');
      await expectLater(
        call('https://example.org/loop'),
        _network('too-many-redirects'),
      );
      // Off-allowlist redirect.
      h.redirect('https://example.org/off', 'https://tracker.example/');
      await expectLater(
        call('https://example.org/off'),
        _network('domain-not-allowed'),
      );
      // Private address.
      h.resolver.answer('api.example.org', [InternetAddress('10.0.0.5')]);
      await expectLater(
        call('https://api.example.org/'),
        _network('address-not-allowed'),
      );
      // DNS.
      h.resolver.answer('cdn.example.org', []);
      await expectLater(
        call('https://cdn.example.org/'),
        _network('dns-failed'),
      );
      // Connect.
      h.connector.refused.add(publicAddress);
      await expectLater(
        call('https://example.org/'),
        _network('connect-failed'),
      );
      h.connector.refused.clear();
      // Protocol.
      h.on('https://example.org/br', (r) {
        r.response.headers.set('content-encoding', 'br');
        r.response.add([1, 2, 3]);
        return r.response.close();
      });
      await expectLater(
        call('https://example.org/br'),
        _network('protocol-error'),
      );
      // The client's own validation (a body on GET is checked here first,
      // a bad header name by the client).
      await expectLater(
        call('https://example.org/', {
          'headers': {'bad name': 'v'},
        }),
        _invalid(),
      );
    });

    test('TLS failure', () async {
      final wrong = await HttpsHarness.start(certificate: 'wrong-host');
      addTearDown(wrong.close);
      await expectLater(
        call('https://example.org/', null, service(world: wrong)),
        _network('tls-failed'),
      );
    });

    test('a phase timeout of the client is a timeout', () async {
      h.on('https://example.org/slow', (r) async {
        await Future<void>.delayed(const Duration(seconds: 2));
        await r.response.close();
      });
      final svc = service(
        timeouts: const SecureHttpTimeouts(
          responseHead: Duration(milliseconds: 100),
        ),
      );
      await expectLater(
        call('https://example.org/slow', null, svc),
        _network('timeout'),
      );
    });

    test('only HostCallErrors escape', () async {
      h.redirect('https://example.org/x', 'https://evil.example/');
      final e = await call('https://example.org/x')
          .then<Object?>((v) => v, onError: (Object e) => e);
      expect(e, isA<HostCallError>());
      expect('$e', isNot(contains('10.')));
    });
  });

  group('deadline', () {
    test('the deadline spans slow redirects', () async {
      for (var i = 0; i < 5; i++) {
        h.on('https://example.org/r$i', (r) async {
          await Future<void>.delayed(const Duration(milliseconds: 150));
          r.response
            ..statusCode = 302
            ..headers.set('location', '/r${i + 1}');
          await r.response.close();
        });
      }
      h.ok('https://example.org/r5', 'done');
      final svc = service(deadline: const Duration(milliseconds: 450));
      final watch = Stopwatch()..start();
      await expectLater(
        call('https://example.org/r0', null, svc),
        _network('timeout'),
      );
      expect(watch.elapsed, lessThan(budget(const Duration(seconds: 3))));
      expect(h.requests.length, lessThan(6));
      await h.relay.allClosed;
      expect(svc.inFlight, 0);
    });

    test('the deadline covers a body that stalls after the head', () async {
      h.on('https://example.org/stall', (r) async {
        r.response.add([1, 2, 3]);
        await r.response.flush();
        await Future<void>.delayed(const Duration(seconds: 5));
        await r.response.close();
      });
      final svc = service(deadline: const Duration(milliseconds: 300));
      await expectLater(
        call('https://example.org/stall', null, svc),
        _network('timeout'),
      );
      await h.relay.allClosed;
    });

    test('waiting for a slot counts against the deadline', () async {
      final gate = Completer<void>();
      h.on('https://example.org/hold', (r) async {
        await gate.future;
        await r.response.close();
      });
      final svc = PluginFetchService(
        pluginId: _id,
        client: h.client(_allow),
        appVersion: '1',
        deadline: const Duration(milliseconds: 300),
        maxConcurrent: 1,
        resultLimitBytes: null,
      );
      final first = call(
        'https://example.org/hold',
        null,
        svc,
      ).then<Object?>((v) => v, onError: (Object e) => e);
      await _until(() => h.requests.isNotEmpty);
      final second = call('https://example.org/hold', null, svc);
      await _until(() => svc.waiting == 1);
      final watch = Stopwatch()..start();
      await expectLater(second, _network('timeout'));
      expect(watch.elapsed, lessThan(budget(const Duration(seconds: 2))));
      expect(await first, isA<HostCallError>());
      gate.complete();
      expect(svc.waiting, 0);
      expect(svc.inFlight, 0);
    });
  });

  group('concurrency', () {
    test('six in flight, the seventh waits, slots are released', () async {
      final gate = Completer<void>();
      h.on('https://example.org/hold', (r) async {
        await gate.future;
        r.response.write('ok');
        await r.response.close();
      });
      final calls = [
        for (var i = 0; i < 9; i++) call('https://example.org/hold'),
      ];
      await _until(() => h.requests.length == fetchMaxConcurrent);
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(h.requests, hasLength(fetchMaxConcurrent));
      expect(fetcher.inFlight, fetchMaxConcurrent);
      expect(fetcher.waiting, 3);
      gate.complete();
      final results = await Future.wait(calls);
      expect(results.map((r) => r['body']), everyElement('ok'));
      expect(h.requests, hasLength(9));
      expect(fetcher.inFlight, 0);
      expect(fetcher.waiting, 0);
    });

    test('plugins do not share slots', () async {
      final gate = Completer<void>();
      h.on('https://example.org/hold', (r) async {
        await gate.future;
        await r.response.close();
      });
      final other = service();
      final a = [
        for (var i = 0; i < fetchMaxConcurrent; i++)
          call('https://example.org/hold'),
      ];
      final b = call('https://example.org/hold', null, other);
      await _until(() => h.requests.length == fetchMaxConcurrent + 1);
      expect(other.inFlight, 1);
      gate.complete();
      await Future.wait([...a, b]);
    });

    test('errors release their slots', () async {
      for (var i = 0; i < 4 * fetchMaxConcurrent; i++) {
        await expectLater(
          call('https://evil.example/'),
          _network('domain-not-allowed'),
        );
      }
      await Future.wait([
        for (var i = 0; i < 20; i++)
          call('https://example.org/missing').then((r) => r['status']),
      ]);
      expect(fetcher.inFlight, 0);
      expect(fetcher.waiting, 0);
    });

    test('cancelled calls release their slots', () async {
      final gate = Completer<void>();
      h.on('https://example.org/hold', (r) async {
        await gate.future;
        await r.response.close();
      });
      addTearDown(() {
        if (!gate.isCompleted) gate.complete();
      });
      final cancels = [for (var i = 0; i < 10; i++) HostCallCancellation()];
      final calls = [
        for (final c in cancels)
          call(
            'https://example.org/hold',
            null,
            null,
            c,
          ).then<Object?>((v) => v, onError: (Object e) => e),
      ];
      await _until(() => h.requests.length == fetchMaxConcurrent);
      expect(fetcher.waiting, 4);
      // Cancel the waiting ones first: they leave the queue at once.
      for (final c in cancels.skip(fetchMaxConcurrent)) {
        c.cancel();
      }
      await _until(() => fetcher.waiting == 0);
      expect(fetcher.inFlight, fetchMaxConcurrent);
      for (final c in cancels.take(fetchMaxConcurrent)) {
        c.cancel();
      }
      final results = await Future.wait(calls);
      for (final e in results) {
        expect(
          e,
          isA<HostCallError>().having((e) => e.reason, 'reason', 'aborted'),
        );
      }
      expect(fetcher.inFlight, 0);
      await h.relay.allClosed;
      // A fresh request still gets a slot.
      gate.complete();
      h.ok('https://example.org/after', 'fine');
      expect((await call('https://example.org/after'))['body'], 'fine');
    });

    test('many cancelled requests leak nothing', () async {
      h.on('https://example.org/slow', (r) async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        r.response.write('x');
        await r.response.close();
      });
      final all = <Future<Object?>>[];
      for (var i = 0; i < 120; i++) {
        final c = HostCallCancellation();
        all.add(
          call(
            'https://example.org/slow',
            null,
            null,
            c,
          ).then<Object?>((v) => v, onError: (Object e) => e),
        );
        if (i % 3 != 0) {
          // Cancel at assorted moments: immediately, or after some turns.
          if (i % 3 == 1) {
            c.cancel();
          } else {
            unawaited(
              Future<void>.delayed(Duration(milliseconds: i % 40), c.cancel),
            );
          }
        }
      }
      await Future.wait(all);
      expect(fetcher.inFlight, 0);
      expect(fetcher.waiting, 0);
      await h.relay.allClosed;
    });

    test('cancelling mid-request closes the connection', () async {
      final stalled = Completer<void>();
      h.on('https://example.org/stall', (r) async {
        r.response.add([1]);
        await r.response.flush();
        stalled.complete();
        await Future<void>.delayed(const Duration(seconds: 30));
      });
      final c = HostCallCancellation();
      final pending = call('https://example.org/stall', null, null, c);
      final settled = pending.then<Object?>((v) => v, onError: (Object e) => e);
      await stalled.future;
      c.cancel();
      expect(await settled, isA<HostCallError>());
      await h.relay.allClosed;
      expect(fetcher.inFlight, 0);
    });
  });

  group('offline', () {
    test('rejects promptly without DNS or a connection', () async {
      probe.online = false;
      final watch = Stopwatch()..start();
      await expectLater(call('https://example.org/'), _network('offline'));
      expect(watch.elapsed, lessThan(budget(const Duration(seconds: 1))));
      expect(h.resolver.lookups, isEmpty);
      expect(h.connector.connected, isEmpty);
      expect(fetcher.inFlight, 0);
      probe.online = true;
      h.ok('https://example.org/', 'back');
      expect((await call('https://example.org/'))['body'], 'back');
    });

    test('a failing probe counts as online', () async {
      probe.failure = StateError('no plugin');
      h.ok('https://example.org/', 'ok');
      expect((await call('https://example.org/'))['status'], 200);
    });

    test('invalid arguments are reported even when offline', () async {
      probe.online = false;
      await expectLater(call(5), _invalid());
      expect(probe.asked, 0);
    });
  });

  group('inside a plugin (real QuickJS)', () {
    late Directory dir;
    var n = 0;
    setUpAll(() => dir = Directory.systemTemp.createTempSync('golpo-fetch-'));
    tearDownAll(() => dir.deleteSync(recursive: true));

    const stubs = '''
async function getDetails(id) { return id; }
''';

    Future<PluginRuntime> load(
      String search, {
      List<String> networkDomains = const ['example.org'],
      HostDispatcher? dispatcher,
    }) async {
      final file = File('${dir.path}/b${n++}.js')
        ..writeAsStringSync('$search\n$stubs');
      final rt = PluginRuntime(
        PluginBundle(
          pluginId: _id,
          capabilities: const {PluginCapability.search},
          bundlePath: file.path,
          sha256: hexOf(
            const DartSha256().hashSync(file.readAsBytesSync()).bytes,
          ),
          apiVersion: const ApiVersion(1, 0),
          networkDomains: networkDomains,
        ),
        hostDispatcher: dispatcher,
        signInFlavour: SignInFlavour.open,
      );
      addTearDown(rt.dispose);
      await rt.load();
      return rt;
    }

    HostServiceRouter router([PluginFetchService? svc]) =>
        HostServiceRouter()
          ..addAll({'fetch': (r) => (svc ?? fetcher).handle(r)});

    test('a plugin without network domains has no host.fetch', () async {
      final rt = await load(
        'async function search() { return typeof host.fetch; }',
        networkDomains: const [],
      );
      expect(await rt.call('search', []), 'undefined');
    });

    test('plugin code fetches JSON from the local TLS server', () async {
      h.on('https://example.org/api', (r) {
        r.response.headers.contentType = ContentType.json;
        r.response.write('{"title":"Dracula","chapters":[1,2,3]}');
        return r.response.close();
      });
      final rt = await load('''
async function search() {
  const r = await host.fetch('https://example.org/api',
      { responseType: 'json', headers: { 'User-Agent': 'E2E/1.0' } });
  return { status: r.status, ct: r.headers['content-type'], url: r.url,
           title: r.body.title, n: r.body.chapters.length };
}''', dispatcher: router());
      final out = await rt.call('search', []);
      expect(out, {
        'status': 200,
        'ct': 'application/json; charset=utf-8',
        'url': 'https://example.org/api',
        'title': 'Dracula',
        'n': 3,
      });
      expect(h.requests.single.header('user-agent'), 'E2E/1.0');
    });

    test(
      'plugin code sees rejections as errors with code and reason',
      () async {
        final rt = await load('''
async function search(url, options) {
  try { await host.fetch(url, options); return 'resolved'; }
  catch (e) { return [e.code, e.reason]; }
}''', dispatcher: router());
        expect(await rt.call('search', ['https://evil.example/']), [
          'network',
          'domain-not-allowed',
        ]);
        expect(await rt.call('search', ['http://example.org/']), [
          'network',
          'insecure-scheme',
        ]);
        expect(
          await rt.call('search', [
            'https://example.org/',
            {'oops': 1},
          ]),
          ['plugin-fault', 'invalid-request'],
        );
        probe.online = false;
        expect(await rt.call('search', ['https://example.org/']), [
          'network',
          'offline',
        ]);
      },
    );

    test('a call that times out cancels its fetch', () async {
      final seen = Completer<void>();
      h.on('https://example.org/hang', (r) async {
        seen.complete();
        await Future<void>.delayed(const Duration(seconds: 30));
      });
      final rt = await load(
        'async function search() { return await host.fetch('
        '"https://example.org/hang"); }',
        dispatcher: router(),
      );
      final pending = rt
          .call('search', [])
          .then<Object?>((v) => v, onError: (Object e) => e);
      await seen.future;
      await rt.dispose();
      expect(await pending, isNotNull);
      await _until(() => fetcher.inFlight == 0);
      await h.relay.allClosed;
    });
  });

  group('router', () {
    test('an unregistered member is a plugin-fault', () async {
      final r = HostServiceRouter();
      await expectLater(
        r.dispatch(
          HostRequest(
            pluginId: _id,
            callId: 1,
            entryPoint: 'search',
            requestId: 1,
            member: 'fetch',
            args: const [],
            cancellation: HostCallCancellation(),
          ),
        ),
        _rejects('plugin-fault', 'unknown-member'),
      );
      r.addAll({'fetch': (_) async => 1});
      expect(() => r.addAll({'fetch': (_) async => 2}), throwsStateError);
    });
  });
}
