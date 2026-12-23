import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_bdd/performance_budget.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

const _m = redactionMarker;

PluginLogEntry _entry(
  String message, {
  String plugin = 'p1',
  Map<String, Object?>? fields,
  String? entryPoint,
  bool fromHost = false,
}) => PluginLogEntry(
  pluginId: plugin,
  time: DateTime.utc(2000),
  level: PluginLogLevel.info,
  message: message,
  fields: fields,
  callId: 7,
  entryPoint: entryPoint,
  fromHost: fromHost,
);

/// Every encoded form of [secret] that redaction promises to hide.
List<String> _forms(String secret) {
  final bytes = utf8.encode(secret);
  final b64 = base64.encode(bytes);
  final b64url = base64Url.encode(bytes);
  final upper = Uri.encodeComponent(secret);
  final lower = upper.replaceAllMapped(
    RegExp('%[0-9A-F]{2}'),
    (m) => m[0]!.toLowerCase(),
  );
  final json = jsonEncode(secret);
  final inner = json.substring(1, json.length - 1);
  final twice = jsonEncode(inner);
  return {
    secret,
    upper,
    lower,
    Uri.encodeQueryComponent(secret),
    b64,
    b64.replaceAll('=', ''),
    b64url,
    b64url.replaceAll('=', ''),
    inner,
    twice.substring(1, twice.length - 1),
  }.toList();
}

/// [secret] with every character as a JSON `\uXXXX` escape.
String _unicodeEscaped(String secret) => [
  for (final c in secret.codeUnits) '\\u${c.toRadixString(16).padLeft(4, '0')}',
].join();

/// Runs the feature's migration steps on a plain in-memory database.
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

void main() {
  late InMemorySecretRegistry registry;
  late SecretRedactor redactor;
  String red(String text, {String plugin = 'p1'}) =>
      redactor.redactText(plugin, text);

  setUp(() {
    registry = InMemorySecretRegistry();
    redactor = SecretRedactor(registry);
  });

  group('secret registry', () {
    test('ignores values shorter than the minimum, but not the minimum', () {
      expect(minRedactedSecretChars, 6);
      registry
        ..add('p1', 'abcde')
        ..add('p1', 'qwerty');
      expect(red('abcde qwerty'), 'abcde $_m');
    });

    test('ignores blank values and values inside the marker', () {
      registry
        ..add('p1', '        ')
        ..add('p1', 'redacted')
        ..add('p1', 'edacte');
      expect(registry.matcherFor('p1').isEmpty, isTrue);
      expect(red('[redacted] redacted   x'), '[redacted] redacted   x');
    });

    test('registers the trimmed value and JSON string leaves', () {
      registry
        ..add('p1', '  padded-secret  ')
        ..add('p1', '{"access":"acc-tok-111","n":{"r":["ref-tok-222"]}}');
      expect(red('a padded-secret b'), 'a $_m b');
      expect(red('x acc-tok-111 y ref-tok-222'), 'x $_m y $_m');
    });

    test('content key bytes are hidden as hex and base64', () {
      final key = List<int>.generate(32, (i) => i * 7 + 3);
      registry.addBytes('p1', key);
      String hex(bool up) {
        final h = key.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
        return up ? h.toUpperCase() : h;
      }

      for (final form in [
        hex(false),
        hex(true),
        base64.encode(key),
        base64Url.encode(key).replaceAll('=', ''),
      ]) {
        final out = red('key=$form.');
        expect(out, isNot(contains(form)), reason: form);
        expect(out, contains(_m));
      }
      registry.removeBytes('p1', key);
      expect(red('x ${hex(false)}'), 'x ${hex(false)}');
    });

    test('remove, clearPlugin and eviction forget values', () {
      registry
        ..add('p1', 'first-secret')
        ..add('p1', 'second-secret');
      registry.remove('p1', 'first-secret');
      expect(red('first-secret second-secret'), 'first-secret $_m');
      registry.clearPlugin('p1');
      expect(red('second-secret'), 'second-secret');
      // Zero-padded so no value is the start of another (the tail rule would
      // hide a text ending in the start of a secret).
      String nth(int i) => 'secret-${i.toString().padLeft(3, '0')}-x';
      for (var i = 0; i <= maxRedactedSecretsPerPlugin; i++) {
        registry.add('p1', nth(i));
      }
      expect(red(nth(0)), nth(0));
      expect(red(nth(1)), _m);
      // Re-adding refreshes, so it survives the next eviction.
      registry
        ..add('p1', nth(1))
        ..add('p1', 'one-more-secret');
      expect(red('${nth(1)} ${nth(2)}'), '$_m ${nth(2)}');
    });

    test('toString never shows a secret', () {
      registry.add('p1', 'very-secret-value');
      expect(registry.toString(), isNot(contains('very-secret-value')));
      expect(
        registry.matcherFor('p1').toString(),
        isNot(contains('very-secret-value')),
      );
      expect(redactor.toString(), isNot(contains('very-secret-value')));
    });

    test("one plugin's secrets never apply to another plugin", () {
      registry.add('p1', 'p1-only-secret');
      registry.add('p2', 'p2-only-secret');
      expect(red('p1-only-secret p2-only-secret'), '$_m p2-only-secret');
      expect(
        red('p1-only-secret p2-only-secret', plugin: 'p2'),
        'p1-only-secret $_m',
      );
      expect(red('p1-only-secret', plugin: 'p3'), 'p1-only-secret');
    });
  });

  group('value-based redaction', () {
    const secret = 'S3cr3t/t0k+en é"x y';

    test('every encoding of a registered secret is hidden', () {
      registry.add('p1', secret);
      final forms = [
        ..._forms(secret),
        _unicodeEscaped(secret),
        // Mixed hex case.
        Uri.encodeComponent(secret).replaceFirst('%2F', '%2f'),
        // Base64 of the secret inside a longer base64 run, both alignments.
        base64.encode(utf8.encode('a$secret!')),
        base64.encode(utf8.encode('ab${secret}xy')),
        base64.encode(utf8.encode('user:$secret')),
      ];
      for (final form in forms) {
        for (final text in [form, 'before $form after', 'x${form}y']) {
          final out = red(text);
          expect(out, contains(_m), reason: text);
          expect(out, isNot(contains(form)), reason: text);
          for (final f in _forms(secret)) {
            expect(out, isNot(contains(f)), reason: '$text: $f');
          }
        }
      }
    });

    test('keeps the text around a raw secret', () {
      registry.add('p1', 'tok-secret-123');
      expect(red('token is tok-secret-123, done'), 'token is $_m, done');
      expect(red('tok-secret-123tok-secret-123'), _m);
    });

    test('the longest secret wins, leaving no tail', () {
      registry
        ..add('p1', 'abcdef')
        ..add('p1', 'abcdefghij')
        ..add('p1', 'cdefghijkl');
      expect(red('xx abcdefghij yy'), 'xx $_m yy');
      expect(red('xx abcdefghijkl yy'), 'xx $_m yy');
    });

    test('a secret cut at the end of a truncated message is hidden', () {
      registry.add('p1', 'long-secret-value-0123456789');
      expect(red('the value is long-secret-val…'), 'the value is $_m…');
      expect(red('ends with long-se'), 'ends with $_m');
      expect(red('ends with long'), 'ends with long');
    });

    test('marker pieces cannot reassemble a secret', () {
      // `ted]xyzzy` would appear if the marker were glued to `xyzzy`.
      registry
        ..add('p1', 'ted]xyzzy')
        ..add('p1', 'other-secret');
      for (final text in [
        'other-secretxyzzy',
        '[redacted]xyzzy',
        '[redacother-secretted]xyzzy',
        '[redac${'other-secret'}ted]xyzzy',
      ]) {
        final out = red(text);
        expect(out, isNot(contains('ted]xyzzy')), reason: text);
        expect(out, isNot(contains('other-secret')), reason: text);
        expect(red(out), out, reason: text);
      }
    });
  });

  group('pattern rules', () {
    const cases = <String, String>{
      // Authorization headers keep the scheme word.
      'Authorization: Bearer abc.def-123': 'Authorization: Bearer $_m',
      'authorization:bearer abc': 'authorization:bearer $_m',
      'AUTHORIZATION :   Basic dXNlcjpwYXNz': 'AUTHORIZATION :   Basic $_m',
      'Proxy-Authorization: Basic abc': 'Proxy-Authorization: Basic $_m',
      'Authorization: Digest username="u", response="abc"':
          'Authorization: Digest $_m',
      'Authorization: mysecrettoken': 'Authorization: $_m',
      'Authorization: Weird abc def': 'Authorization: $_m',
      'GET /x\nAuthorization: Bearer abc\nAccept: */*':
          'GET /x\nAuthorization: Bearer $_m\nAccept: */*',
      'Authorization: Bearer [redacted]': 'Authorization: Bearer $_m',
      // Cookies keep names and well-formed attributes.
      'Cookie: sid=abc123; theme=dark': 'Cookie: sid=$_m; theme=$_m',
      'cookie:a=1;b': 'cookie:a=$_m;$_m',
      'Set-Cookie: sid=abc; Path=/; Expires=Wed, 21 Oct 2015 07:28:00 GMT; '
              'Max-Age=3600; Domain=.x.test; HttpOnly; Secure; SameSite=Lax':
          'Set-Cookie: sid=$_m; Path=/; Expires=Wed, 21 Oct 2015 07:28:00 GMT; '
          'Max-Age=3600; Domain=.x.test; HttpOnly; Secure; SameSite=Lax',
      'Set-Cookie: a=1; Path=/, b=2': 'Set-Cookie: a=$_m; Path=$_m',
      'Set-Cookie: a=1; Expires=never; Odd=x; Flag':
          'Set-Cookie: a=$_m; Expires=$_m; Odd=$_m; $_m',
      'X-Cookie: abc': 'X-Cookie: abc',
      // Header names in JSON-like text.
      '{"Authorization":"Bearer abc","x":1}':
          '{"Authorization":"Bearer $_m","x":1}',
      '{"set-cookie": "sid=abc; Path=/"}': '{"set-cookie": "sid=$_m; Path=/"}',
      // Sensitive keys in JSON-like text.
      r'{\"access_token\":\"abc\",\"n\":1}':
          '{\\"access_token\\":\\"$_m\\",\\"n\\":1}',
      "{'password': 'hunter2'}": "{'password': '$_m'}",
      '{"contentKey":{"scheme":"aes-256-gcm","key":"AAAA"},"n":1}':
          '{"contentKey":$_m,"n":1}',
      '{"token": 12345678, "ok": true, "refresh_token": null}':
          '{"token": $_m, "ok": true, "refresh_token": null}',
      '{"clientSecret": "a\\"b"}': '{"clientSecret": "$_m"}',
      '{"code": "not-entitled", "key": "sort"}':
          '{"code": "not-entitled", "key": "sort"}',
      // Token-like parameters.
      'GET https://api.test/x?access_token=abc&page=2':
          'GET https://api.test/x?access_token=$_m&page=2',
      'https://x.test/cb#access_token=abc&state=1':
          'https://x.test/cb#access_token=$_m&state=1',
      'username=bob&password=hunter2': 'username=bob&password=$_m',
      'https://x/?API_KEY=abc': 'https://x/?API_KEY=$_m',
      'https://x/?code=abc&sig=def': 'https://x/?code=$_m&sig=$_m',
      'https://x/?X-Amz-Signature=abc&X-Amz-Credential=d%2Fe':
          'https://x/?X-Amz-Signature=$_m&X-Amz-Credential=$_m',
      '?a=1&amp;token=abc': '?a=1&amp;token=$_m',
      'https://x/?access%5Ftoken=abc': 'https://x/?access%5Ftoken=$_m',
      'https://x/?user[password]=abc': 'https://x/?user[password]=$_m',
      'csrf_token=abc; Path=/': 'csrf_token=$_m; Path=/',
      'https://x/?page=2&sort=name': 'https://x/?page=2&sort=name',
      'https://x/?token=': 'https://x/?token=',
      // URL userinfo.
      'https://bob:hunter2@host.test/x': 'https://$_m@host.test/x',
      'https://TOKEN@github.com/a.git': 'https://$_m@github.com/a.git',
      'https://[::1]:8080/x': 'https://[::1]:8080/x',
      // curl.
      'curl -u bob:hunter2 https://x': 'curl -u $_m https://x',
      'curl --user=bob:pw https://x': 'curl --user=$_m https://x',
      "curl -H 'Authorization: Bearer abc' https://x":
          "curl -H 'Authorization: Bearer $_m' https://x",
      'curl -H "Cookie: a=b; c=d" https://x':
          'curl -H "Cookie: a=$_m; c=$_m" https://x',
      "curl -b 'sid=abc' https://x": "curl -b 'sid=$_m' https://x",
      'curl --oauth2-bearer abc https://x':
          'curl --oauth2-bearer $_m https://x',
      // Heuristics.
      'retrying with bearer abcdef123': 'retrying with bearer $_m',
      'jwt eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.sig_nature-x end':
          'jwt $_m end',
      // Ordinary text is left alone.
      'Basic settings changed': 'Basic settings changed',
      'the cookie jar has 3 entries': 'the cookie jar has 3 entries',
      'page 2 loaded': 'page 2 loaded',
      'bearer of bad news': 'bearer of bad news',
      'a == b': 'a == b',
      '': '',
    };

    for (final MapEntry(:key, :value) in cases.entries) {
      test(key.isEmpty ? '(empty)' : key, () {
        expect(red(key), value);
        expect(red(value), value, reason: 'idempotent');
      });
    }

    test('apply with an empty registry and to host notices', () {
      final out = redactor.redact(
        _entry('fetch GET https://x/?token=abc 200', fromHost: true),
      );
      expect(out.message, 'fetch GET https://x/?token=$_m 200');
      expect(out.fromHost, isTrue);
    });
  });

  group('fields', () {
    test('sensitive keys, headers, pairs and tuples at any depth', () {
      registry.add('p1', 'registered-secret');
      final out = redactor
          .redact(
            _entry(
              'm',
              fields: {
                'url': 'https://x/?token=abc&p=1',
                'status': 200,
                'request': {
                  'headers': {
                    'Authorization': 'Bearer abc',
                    'COOKIE': 'a=1; b=2',
                    'set-cookie': ['s=1; Path=/', 's2=2', 42],
                    'Accept': 'text/html',
                  },
                  'pairs': [
                    {'name': 'Authorization', 'value': 'Basic xyz'},
                    {'key': 'access_token', 'value': 'abc'},
                    ['Cookie', 'k=v'],
                    ['code', 'oauth-code'],
                    ['page', '2'],
                  ],
                },
                'deep': {
                  'a': [
                    {'refreshToken': 'r'},
                    {'password': 123456},
                    {'secret': null, 'auth': true},
                  ],
                },
                'contentKey': {'scheme': 'aes-256-gcm', 'key': 'AAAA'},
                'code': 'not-entitled',
                'note': 'value registered-secret here',
              },
            ),
          )
          .fields!;
      expect(out, {
        'url': 'https://x/?token=$_m&p=1',
        'status': 200,
        'request': {
          'headers': {
            'Authorization': 'Bearer $_m',
            'COOKIE': 'a=$_m; b=$_m',
            'set-cookie': ['s=$_m; Path=/', 's2=$_m', _m],
            'Accept': 'text/html',
          },
          'pairs': [
            {'name': 'Authorization', 'value': 'Basic $_m'},
            {'key': 'access_token', 'value': _m},
            ['Cookie', 'k=$_m'],
            ['code', _m],
            ['page', '2'],
          ],
        },
        'deep': {
          'a': [
            {'refreshToken': _m},
            {'password': _m},
            {'secret': null, 'auth': true},
          ],
        },
        'contentKey': _m,
        'code': 'not-entitled',
        'note': 'value $_m here',
      });
      expect(jsonDecode(jsonEncode(out)), out);
    });

    test('keys holding secrets are redacted and kept distinct', () {
      registry
        ..add('p1', 'secret-key-one')
        ..add('p1', 'secret-key-two');
      final out = redactor
          .redact(
            _entry(
              'm',
              fields: {'secret-key-one': 1, 'secret-key-two': 2, _m: 3},
            ),
          )
          .fields!;
      expect(out, {_m: 1, '$_m#2': 2, '$_m#3': 3});
    });

    test('a secret held in a number withholds the fields', () {
      registry.add('p1', '987654321');
      final out = redactor.redact(_entry('m', fields: {'n': 987654321}));
      expect(out.fields, {'fields': _m});
    });

    test('a secret formed only by JSON escaping withholds the fields', () {
      registry.add('p1', r'ab\"cd');
      final out = redactor.redact(_entry('m', fields: {'n': 'ab"cd'}));
      expect(jsonEncode(out.fields), isNot(contains(r'ab\"cd')));
    });

    test('nesting beyond the limit becomes the marker', () {
      Object? nested = 'leaf';
      for (var i = 0; i < maxRedactionDepth + 10; i++) {
        nested = {'k': nested};
      }
      final out = redactor.redact(
        _entry('m', fields: nested! as Map<String, Object?>),
      );
      expect(jsonEncode(out.fields), contains(_m));
      expect(jsonEncode(out.fields), isNot(contains('leaf')));
    });

    test('fields that are not JSON are dropped, never passed through', () {
      final out = redactor.redact(
        _entry('m', fields: {'k': _Leaky(), 'n': double.nan}),
      );
      expect(out.fields, isNull);
      expect(out.message, 'm [fields omitted]');
    });

    test('a redactor whose registry throws withholds the entry', () {
      final out = SecretRedactor(_ThrowingRegistry())
          .redact(_entry('tok', fields: {'a': 'b'}));
      expect(out.message, '[log entry withheld: redaction failed]');
      expect(out.fields, isNull);
      expect(out.fromHost, isTrue);
    });
  });

  group('guarantees', () {
    const secrets = [
      'tok-Secret-123',
      'p@ss w/rd é+ü',
      'ted]xyzzy',
      'eyJhbGciOiJub25lIn0',
      'Z9/+Zm9vYmFy==',
    ];
    final pieces = [
      for (final s in secrets) ..._forms(s),
      for (final s in secrets) s.substring(0, s.length ~/ 2),
      for (final s in secrets) s.substring(s.length ~/ 2),
      _m,
      '[redac',
      'ted]',
      '%',
      '%2',
      r'\',
      r'\"',
      '"',
      "'",
      '=',
      '&',
      ':',
      ' ',
      '\n',
      ';',
      '{',
      '}',
      '[',
      ']',
      '@',
      '://',
      'Authorization: ',
      'Cookie: ',
      'Set-Cookie: ',
      'Bearer ',
      'token=',
      '"token":',
      '-u ',
      'eyJ',
      '.',
      '\uD800',
      '\uDC00',
      '😀',
      '…',
      'plain words',
    ];

    String randomText(Random rnd) => [
      for (var i = rnd.nextInt(30); i > 0; i--)
        pieces[rnd.nextInt(pieces.length)],
    ].join();

    Object? randomValue(Random rnd, int depth) => switch (depth > 4
        ? 0
        : rnd.nextInt(6)) {
      0 || 1 => randomText(rnd),
      2 => rnd.nextInt(1 << 30),
      3 => {
        for (var i = rnd.nextInt(4); i > 0; i--)
          randomText(rnd): randomValue(rnd, depth + 1),
      },
      4 => [
        for (var i = rnd.nextInt(4); i > 0; i--) randomValue(rnd, depth + 1),
      ],
      _ => rnd.nextBool() ? null : rnd.nextBool(),
    };

    void expectClean(String out, String reason) {
      for (final s in secrets) {
        for (final f in _forms(s)) {
          expect(out, isNot(contains(f)), reason: '$reason: $f');
        }
      }
    }

    test('fuzz: never throws, idempotent, no registered secret left', () {
      for (final s in secrets) {
        registry.add('p1', s);
      }
      final rnd = Random(211);
      for (var n = 0; n < 1500; n++) {
        final text = randomText(rnd);
        final out = red(text);
        expectClean(out, text);
        expect(red(out), out, reason: text);
        final entry = _entry(
          text,
          fields: {'f': randomValue(rnd, 0), randomText(rnd): randomText(rnd)},
          entryPoint: randomText(rnd),
        );
        final once = redactor.redact(entry);
        expect(once.fromHost, isFalse, reason: text);
        final encoded = jsonEncode(once.fields);
        expectClean(encoded, encoded);
        expectClean(once.message, text);
        expectClean(once.entryPoint!, text);
        expect(jsonDecode(encoded), once.fields);
        final twice = redactor.redact(once);
        expect(twice.message, once.message);
        expect(twice.fields, once.fields);
      }
    });

    test('nothing a plugin logs turns redaction off', () {
      registry.add('p1', 'tok-Secret-123');
      for (final text in [
        '[redacted] tok-Secret-123',
        '${'"' * 50}tok-Secret-123',
        '%%%%tok-Secret-123',
        '\\\\\\tok-Secret-123',
        '\uD800tok-Secret-123\uDC00',
        '[log entry withheld: redaction failed] tok-Secret-123',
        '${'{' * 300}tok-Secret-123${'}' * 300}',
      ]) {
        expect(red(text), isNot(contains('tok-Secret-123')), reason: text);
      }
    });

    test('adversarial input costs linear work and finishes', () {
      for (final s in secrets) {
        registry.add('p1', s);
      }
      final inputs = <String>[
        'a=' * 2000,
        'a' * 4000,
        '"' * 4000,
        "'a'" * 1333,
        '{"token":' * 444,
        '{"token":"${r'\"' * 1995}',
        '"a":' * 1000,
        'eyJ' * 1333,
        'eyJa.' * 800,
        '://' * 1333,
        '://a@' * 800,
        'Authorization:' * 285,
        'Authorization: "' * 250,
        'Cookie: ${';' * 3990}',
        'Set-Cookie: ${'a=b; ' * 660}',
        '%41' * 1333,
        r'A' * 666,
        '-u ' * 1333,
        '--cookie ' * 444,
        'bearer ' * 571,
        '${'a' * 127}=' * 31,
        'token=' * 666,
        '[redacted]' * 400,
        'tok-Secret-12' * 300,
        '${'tok-Secret-12' * 300}…',
      ];
      final watch = Stopwatch()..start();
      for (final input in inputs) {
        final before = redactor.workUnits;
        final out = red(input);
        final spent = redactor.workUnits - before;
        // At most two passes are needed; each is far below the backstop.
        expect(
          spent,
          lessThan(100 * (input.length + 16)),
          reason: input.substring(0, 20),
        );
        expect(red(out), out, reason: input.substring(0, 20));
      }
      expect(watch.elapsed, lessThan(budget(const Duration(seconds: 20))));
    });

    test('huge strings are handled', () {
      registry.add('p1', 'tok-Secret-123');
      final huge = '${'x' * 200000} tok-Secret-123 ${'y' * 200000}';
      final out = red(huge);
      expect(out, isNot(contains('tok-Secret-123')));
      expect(out.length, huge.length - 'tok-Secret-123'.length + _m.length);
    });
  });

  group('through PluginLogStore', () {
    late LibraryDatabase db;
    late FakeClock clock;

    setUp(() async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      db = LibraryDatabase(NativeDatabase.memory());
      clock = FakeClock();
      for (final step in pluginLibraryFeature().steps) {
        await step.apply(_Ctx(db));
      }
    });
    tearDown(() => db.close());

    Future<String> everythingStored() async {
      final rows = await db.customSelect('SELECT * FROM plugin_logs').get();
      return rows.map((r) => r.data.toString()).join('\n');
    }

    test('nothing unredacted is stored or exported', () async {
      final store = PluginLogStore(db, secrets: registry, clock: clock);
      registry.add('p1', 'tok-secret-123');
      store
        ..add(_entry('read tok-secret-123'))
        ..add(
          _entry(
            'fetch GET https://x/?access_token=abc 200',
            fields: {
              'headers': {'Authorization': 'Bearer tok-secret-123'},
              'b64': base64.encode(utf8.encode('tok-secret-123')),
            },
            fromHost: true,
          ),
        )
        ..add(_entry('Cookie: sid=cookieval'))
        ..add(_entry('tok-secret-123', plugin: 'p2'));
      await store.flush();
      final stored = await everythingStored();
      expect(stored, isNot(contains('cookieval')));
      expect(stored, isNot(contains('access_token=abc')));
      final p1 = await store.query('p1');
      expect(p1.map((r) => r.message), [
        'Cookie: sid=$_m',
        'fetch GET https://x/?access_token=$_m 200',
        'read $_m',
      ]);
      expect(p1[1].fields, {
        'headers': {'Authorization': 'Bearer $_m'},
        'b64': _m,
      });
      for (final f in _forms('tok-secret-123')) {
        expect(
          [for (final r in p1) '${r.message} ${r.fieldsJson}'].join(),
          isNot(contains(f)),
        );
      }
      // Another plugin's secrets do not apply to p2's entries.
      expect((await store.query('p2')).single.message, 'tok-secret-123');
      final exported = await store.export('p1');
      expect(exported.map((r) => r.message), [
        'read $_m',
        'fetch GET https://x/?access_token=$_m 200',
        'Cookie: sid=$_m',
      ]);
      await store.dispose();
    });

    test('entries stored before a secret was registered are redacted on '
        'export (stored rows are not rewritten)', () async {
      final store = PluginLogStore(db, secrets: registry, clock: clock);
      store.add(_entry('early late-registered-secret'));
      await store.flush();
      registry.add('p1', 'late-registered-secret');
      expect(await everythingStored(), contains('late-registered-secret'));
      final exported = await store.export('p1');
      expect(exported.single.message, 'early $_m');
      await store.dispose();
    });

    test(
      'redaction happens when the entry is added, before buffering',
      () async {
        final store = PluginLogStore(db, secrets: registry, clock: clock);
        registry.add('p1', 'short-lived-secret');
        store.add(_entry('x short-lived-secret'));
        registry.clearPlugin('p1');
        await store.flush();
        expect(await everythingStored(), isNot(contains('short-lived-secret')));
        await store.dispose();
      },
    );

    test('an extra redactor cannot bypass the built-in one', () async {
      final store = PluginLogStore(
        db,
        secrets: registry,
        clock: clock,
        extraRedactor: (e) => e,
      );
      registry.add('p1', 'tok-secret-123');
      store.add(_entry('tok-secret-123 Authorization: Bearer abc'));
      expect(
        (await store.query('p1')).single.message,
        '$_m Authorization: Bearer $_m',
      );
      await store.dispose();
    });
  });
}

final class _Leaky {
  Object toJson() => 'leaked';
}

final class _ThrowingRegistry implements SecretRegistry {
  @override
  void add(String pluginId, String value) {}
  @override
  void addBytes(String pluginId, List<int> bytes) {}
  @override
  void clearPlugin(String pluginId) {}
  @override
  SecretMatcher matcherFor(String pluginId) => throw StateError('boom');
  @override
  void remove(String pluginId, String value) {}
  @override
  void removeBytes(String pluginId, List<int> bytes) {}
}
