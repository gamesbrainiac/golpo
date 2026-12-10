import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/src/logging/secret_registry.dart'
    show RedactionWork;
import 'package:golpo_plugin_host/src/services/cookie_rules.dart';
import 'package:test/test.dart';

import '../support/https_harness.dart';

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

final _t0 = DateTime.utc(2026, 12, 10, 12);

/// A value long enough to be registered as a secret.
const _secret = 'sess-7f3a9c1e5b2d4a60';

Uri _u(String url) => Uri.parse(url);

RawCookie _parse(String line) {
  final c = parseSetCookie(line);
  expect(c, isNotNull, reason: line);
  return c!;
}

StoredCookie? _accept(String line, String url, {DateTime? now}) =>
    acceptCookie(_parse(line), _u(url), now ?? _t0);

void main() {
  group('parseSetCookie', () {
    test('a plain cookie', () {
      final c = _parse('sid=abc');
      expect((c.name, c.value), ('sid', 'abc'));
      expect(c.domainAttribute, isNull);
      expect(c.secure, isFalse);
    });

    test('trimming, = in the value, flags in any case', () {
      final c = _parse(
        ' sid =  x=y z ; Path=/p ; SECURE ;httponly; SameSite=Lax',
      );
      expect((c.name, c.value), ('sid', 'x=y z'));
      expect(c.pathAttribute, '/p');
      expect(c.secure, isTrue);
      expect(c.httpOnly, isTrue);
      expect(c.sameSite, 'lax');
    });

    test('an empty value is a valid cookie', () {
      expect(_parse('sid=').value, '');
    });

    test('quotes are part of the value', () {
      expect(_parse('sid="a b"').value, '"a b"');
    });

    final malformed = <String, String>{
      'no equals sign': 'sid',
      'empty name': '=value',
      'blank name': '  =value',
      'space in the name': 'a b=c',
      'quote in the name': 'a"b=c',
      'comma in the name': 'a,b=c',
      'backslash in the name': r'a\b=c',
      'non-ASCII name': 'café=1',
      'non-ASCII value': 'a=café',
      'NUL': 'a=b\u0000c',
      'CR': 'a=b\rc',
      'LF': 'a=b\nc',
      'other control character': 'a=b\u0001c',
      'DEL': 'a=b\u007fc',
      'control character in an attribute': 'a=b; Path=/x\u0001',
      'empty header': '',
      'only attributes': '; Path=/',
    };
    for (final MapEntry(:key, :value) in malformed.entries) {
      test('ignored: $key', () => expect(parseSetCookie(value), isNull));
    }

    test('a tab inside the value is refused, a tab around it is trimmed', () {
      expect(parseSetCookie('a=b\tc'), isNull);
      expect(_parse('a=b\t').value, 'b');
    });

    test('name plus value of exactly 4096 bytes is kept, one more is not', () {
      final ok = 'n=${'v' * (cookieMaxNameValueBytes - 1)}';
      expect(parseSetCookie(ok), isNotNull);
      expect(parseSetCookie('${ok}v'), isNull);
      expect(parseSetCookie('n=${'v' * 100000}'), isNull);
    });

    test('an oversized attribute is ignored and the cookie is kept', () {
      final c = _parse(
        'a=b; Path=/${'x' * 1100}; Domain=${'d' * 1100}; Max-Age=60',
      );
      expect(c.pathAttribute, isNull);
      expect(c.domainAttribute, isNull);
      expect(c.maxAgeSeconds, 60);
    });

    test('attributes beyond the limit are ignored', () {
      final filler = List.filled(cookieMaxAttributes, 'x=1').join('; ');
      expect(_parse('a=b; $filler; Secure').secure, isFalse);
      expect(_parse('a=b; Secure; $filler').secure, isTrue);
    });

    test('the last of a repeated attribute wins', () {
      final c = _parse(
        'a=b; Domain=a.example.org; Domain=b.example.org; '
        'Path=/1; Path=/2; Max-Age=1; Max-Age=2',
      );
      expect(c.domainAttribute, 'b.example.org');
      expect(c.pathAttribute, '/2');
      expect(c.maxAgeSeconds, 2);
    });

    test('Path must start with /, empty Domain and Path are ignored', () {
      expect(_parse('a=b; Path=x').pathAttribute, isNull);
      expect(_parse('a=b; Path=').pathAttribute, isNull);
      expect(_parse('a=b; Domain=').domainAttribute, isNull);
    });

    final maxAges = <String, int?>{
      '60': 60,
      '0': 0,
      '-5': -5,
      '+5': null,
      '5.5': null,
      '1e3': null,
      '': null,
      'abc': null,
      '99999999999999999999999': 1 << 40,
      '-99999999999999999999999': -(1 << 40),
    };
    for (final MapEntry(:key, :value) in maxAges.entries) {
      test('Max-Age="$key" is $value', () {
        expect(_parse('a=b; Max-Age=$key').maxAgeSeconds, value);
      });
    }

    test('SameSite values other than the three are ignored', () {
      expect(_parse('a=b; SameSite=Strict').sameSite, 'strict');
      expect(_parse('a=b; SameSite=NONE').sameSite, 'none');
      expect(_parse('a=b; SameSite=weird').sameSite, isNull);
    });

    test('unknown attributes are ignored', () {
      final c = _parse('a=b; Priority=High; Partitioned; Foo=bar');
      expect(c.name, 'a');
    });

    test('toString never shows the value', () {
      expect(_parse('a=$_secret').toString(), isNot(contains(_secret)));
    });
  });

  group('parseCookieDate', () {
    final dates = <String, DateTime?>{
      'Sun, 06 Nov 1994 08:49:37 GMT': DateTime.utc(1994, 11, 6, 8, 49, 37),
      'Sunday, 06-Nov-94 08:49:37 GMT': DateTime.utc(1994, 11, 6, 8, 49, 37),
      'Sun Nov  6 08:49:37 1994': DateTime.utc(1994, 11, 6, 8, 49, 37),
      'Wed, 09 Jun 2021 10:18:14 GMT': DateTime.utc(2021, 6, 9, 10, 18, 14),
      'Thu, 01-Jan-2037 00:00:00 GMT': DateTime.utc(2037),
      '1 jan 70 1:2:3': DateTime.utc(1970, 1, 1, 1, 2, 3),
      '1 jan 69 1:2:3': DateTime.utc(2069, 1, 1, 1, 2, 3),
      '1 jan 0 1:2:3': null,
      '31 Feb 2021 00:00:00': null,
      '29 Feb 2024 00:00:00': DateTime.utc(2024, 2, 29),
      '29 Feb 2023 00:00:00': null,
      '1 Jan 1600 00:00:00': null,
      '1 Jan 1601 00:00:00': DateTime.utc(1601),
      '32 Jan 2021 00:00:00': null,
      '1 Jan 2021 24:00:00': null,
      '1 Jan 2021 00:60:00': null,
      '1 Jan 2021 00:00:60': null,
      '1 Jan 2021': null,
      'Jan 2021 00:00:00': null,
      '1 2021 00:00:00': null,
      'garbage': null,
      '': null,
    };
    for (final MapEntry(:key, :value) in dates.entries) {
      test('"$key"', () => expect(parseCookieDate(key), value));
    }
  });

  group('acceptCookie: host, Domain and path', () {
    test('no Domain makes a host-only cookie of the response host', () {
      final c = _accept('a=b', 'https://API.Example.org/x/y')!;
      expect((c.domain, c.hostOnly, c.path), ('api.example.org', true, '/x'));
    });

    test('a Domain makes a domain cookie, a leading dot is dropped', () {
      for (final d in ['example.org', '.example.org', 'EXAMPLE.ORG']) {
        final c = _accept('a=b; Domain=$d', 'https://api.example.org/')!;
        expect((c.domain, c.hostOnly), ('example.org', false), reason: d);
      }
    });

    test('a Domain equal to the response host is a domain cookie', () {
      final c = _accept('a=b; Domain=example.org', 'https://example.org/')!;
      expect((c.domain, c.hostOnly), ('example.org', false));
    });

    final refused = <String, (String, String)>{
      'a sibling domain': ('a=b; Domain=cdn.example.org', 'api.example.org'),
      'a child domain': ('a=b; Domain=x.api.example.org', 'api.example.org'),
      'a parent that only looks like one': (
        'a=b; Domain=ample.org',
        'example.org',
      ),
      'another site': ('a=b; Domain=evil.net', 'example.org'),
      'a public suffix': ('a=b; Domain=org', 'example.org'),
      'a multi-label public suffix': ('a=b; Domain=co.uk', 'shop.co.uk'),
      'a private-section public suffix': (
        'a=b; Domain=github.io',
        'user.github.io',
      ),
      'a wildcard public suffix': ('a=b; Domain=ck', 'www.example.ck'),
      'an IP address': ('a=b; Domain=93.184.215.14', 'example.org'),
      'a name with a port': ('a=b; Domain=example.org:443', 'example.org'),
      'a name with a slash': ('a=b; Domain=example.org/x', 'example.org'),
      'a lone dot': ('a=b; Domain=.', 'example.org'),
      'a wildcard': ('a=b; Domain=*.example.org', 'api.example.org'),
      'a url': ('a=b; Domain=https://example.org', 'example.org'),
      'a non-https response': ('a=b', 'http://example.org/'),
    };
    for (final MapEntry(:key, :value) in refused.entries) {
      test('refused: $key', () {
        final raw = parseSetCookie(value.$1);
        expect(raw, isNotNull);
        final url = value.$2.contains('://')
            ? value.$2
            : 'https://${value.$2}/';
        expect(acceptCookie(raw!, _u(url), _t0), isNull);
      });
    }

    test('a public suffix Domain equal to the response host is host-only', () {
      final c = _accept('a=b; Domain=github.io', 'https://github.io/')!;
      expect((c.domain, c.hostOnly), ('github.io', true));
    });

    test('an IP response host gets no cookies', () {
      expect(_accept('a=b', 'https://93.184.215.14/'), isNull);
      expect(_accept('a=b', 'https://[::1]/'), isNull);
    });

    final defaultPaths = <String, String>{
      '': '/',
      '/': '/',
      '/a': '/',
      '/a/': '/a',
      '/a/b': '/a',
      '/a/b/c.html': '/a/b',
      'x': '/',
    };
    for (final MapEntry(:key, :value) in defaultPaths.entries) {
      test('default path of "$key" is $value', () {
        expect(defaultCookiePath(key), value);
      });
    }

    test('an explicit Path is used as is', () {
      expect(
        _accept('a=b; Path=/books', 'https://example.org/x/y')!.path,
        '/books',
      );
    });
  });

  group('acceptCookie: lifetime', () {
    test('Max-Age wins over Expires', () {
      final c = _accept(
        'a=b; Expires=Wed, 09 Jun 2021 10:18:14 GMT; Max-Age=120',
        'https://example.org/',
      )!;
      expect(c.expires, _t0.add(const Duration(seconds: 120)));
      expect(c.session, isFalse);
    });

    test('Expires alone is used', () {
      final c = _accept(
        'a=b; Expires=Thu, 01-Jan-2027 00:00:00 GMT',
        'https://example.org/',
      )!;
      expect(c.expires, DateTime.utc(2027));
    });

    test('Max-Age 0 or less and a past Expires are already expired', () {
      expect(
        _accept('a=b; Max-Age=0', 'https://example.org/')!.isExpired(_t0),
        isTrue,
      );
      expect(
        _accept('a=b; Max-Age=-1', 'https://example.org/')!.isExpired(_t0),
        isTrue,
      );
      expect(
        _accept(
          'a=b; Expires=Wed, 09 Jun 2021 10:18:14 GMT',
          'https://example.org/',
        )!.isExpired(_t0),
        isTrue,
      );
    });

    test('lifetimes are cut to 400 days', () {
      final far = _accept('a=b; Max-Age=999999999', 'https://example.org/')!;
      expect(far.expires, _t0.add(cookieMaxLifetime));
      final dated = _accept(
        'a=b; Expires=Fri, 01 Jan 2100 00:00:00 GMT',
        'https://example.org/',
      )!;
      expect(dated.expires, _t0.add(cookieMaxLifetime));
    });

    test('a session cookie gets the session lifetime and is marked', () {
      final c = _accept('a=b', 'https://example.org/')!;
      expect(c.session, isTrue);
      expect(c.expires, _t0.add(cookieSessionLifetime));
    });

    test('an unparsable Expires makes a session cookie', () {
      final c = _accept('a=b; Expires=soon', 'https://example.org/')!;
      expect(c.session, isTrue);
    });
  });

  group('acceptCookie: prefixes', () {
    const url = 'https://example.org/';
    final cases = <String, bool>{
      '__Secure-a=1; Secure': true,
      '__Secure-a=1': false,
      '__secure-a=1': false,
      '__SECURE-a=1; Secure; Domain=example.org': true,
      '__Host-a=1; Secure; Path=/': true,
      '__Host-a=1; Secure; Path=/; HttpOnly': true,
      '__host-a=1; Secure; Path=/': true,
      '__Host-a=1; Path=/': false,
      '__Host-a=1; Secure': false,
      '__Host-a=1; Secure; Path=/x': false,
      '__Host-a=1; Secure; Path=/; Domain=example.org': false,
      '__Host-a=1; Secure; Domain=example.org; Path=/': false,
      '_Host-a=1': true,
      'x__Host-a=1': true,
    };
    for (final MapEntry(:key, :value) in cases.entries) {
      test('$key is ${value ? 'stored' : 'refused'}', () {
        expect(_accept(key, url) != null, value);
      });
    }
  });

  group('matching', () {
    final paths = <(String, String, bool)>[
      ('/', '/', true),
      ('/a', '/', true),
      ('', '/', true),
      ('/a', '/a', true),
      ('/a/', '/a', true),
      ('/a/b', '/a', true),
      ('/a/b', '/a/', true),
      ('/ab', '/a', false),
      ('/a', '/a/', false),
      ('/', '/a', false),
      ('/b', '/a', false),
      ('/A', '/a', false),
    ];
    for (final (request, cookie, expected) in paths) {
      test('request $request, cookie path $cookie: $expected', () {
        expect(pathMatches(request, cookie), expected);
      });
    }

    final domains = <(String, String, bool)>[
      ('example.org', 'example.org', true),
      ('api.example.org', 'example.org', true),
      ('a.b.example.org', 'example.org', true),
      ('example.org', 'api.example.org', false),
      ('badexample.org', 'example.org', false),
      ('example.org.evil.net', 'example.org', false),
      ('cdn.example.org', 'api.example.org', false),
    ];
    for (final (host, domain, expected) in domains) {
      test('host $host, domain $domain: $expected', () {
        expect(domainMatches(host, domain), expected);
      });
    }

    test('a host-only cookie is not sent to a subdomain', () {
      final c = _accept('a=b', 'https://example.org/')!;
      expect(cookieMatches(c, 'example.org', '/'), isTrue);
      expect(cookieMatches(c, 'api.example.org', '/'), isFalse);
    });

    test('a domain cookie is sent to subdomains', () {
      final c = _accept('a=b; Domain=example.org', 'https://example.org/')!;
      expect(cookieMatches(c, 'api.example.org', '/'), isTrue);
      expect(cookieMatches(c, 'example.net', '/'), isFalse);
    });
  });

  group('the jar', () {
    late LibraryDatabase db;
    late DateTime now;
    late InMemorySecretRegistry secrets;
    late PluginCookieStore store;
    late PluginCookieJar jar;

    PluginCookieStore open({CookieLimits limits = const CookieLimits()}) =>
        PluginCookieStore(
          db,
          clock: () => now,
          secrets: secrets,
          limits: limits,
        );

    Future<void> migrate(LibraryDatabase target) async {
      for (final step in pluginLibraryFeature().steps) {
        await step.apply(_Ctx(target));
      }
    }

    Future<void> set(PluginCookieJar j, String url, List<String> lines) async {
      j.onResponse(_u(url), 200, {'set-cookie': lines});
      await j.flush();
    }

    Future<String?> header(PluginCookieJar j, String url) async =>
        (await j.headersFor(_u(url)))['cookie'];

    Future<List<Map<String, Object?>>> rows([String? plugin]) async => [
      for (final r
          in await db
              .customSelect(
                'SELECT * FROM plugin_cookies '
                '${plugin == null ? '' : "WHERE plugin_id = '$plugin' "}'
                'ORDER BY plugin_id, domain, path, name',
              )
              .get())
        r.data,
    ];

    setUp(() async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      db = LibraryDatabase(NativeDatabase.memory());
      await migrate(db);
      now = _t0;
      secrets = InMemorySecretRegistry();
      store = open();
      jar = store.jarFor('p');
    });
    tearDown(() => db.close());

    group('storing and sending', () {
      test('a cookie set by a response is sent to the same host', () async {
        await set(jar, 'https://example.org/', ['sid=abc; Path=/']);
        expect(await header(jar, 'https://example.org/books'), 'sid=abc');
        expect(await header(jar, 'https://example.org/'), 'sid=abc');
      });

      test('nothing is sent before anything is set', () async {
        expect(await jar.headersFor(_u('https://example.org/')), isEmpty);
      });

      test(
        'a host-only cookie goes nowhere else, a Domain one to subdomains',
        () async {
          await set(jar, 'https://api.example.org/', [
            'only=1',
            'wide=2; Domain=example.org',
          ]);
          expect(
            await header(jar, 'https://api.example.org/'),
            contains('only=1'),
          );
          expect(await header(jar, 'https://cdn.example.org/'), 'wide=2');
          expect(await header(jar, 'https://example.org/'), 'wide=2');
          expect(await header(jar, 'https://example.net/'), isNull);
        },
      );

      test('a path-scoped cookie is sent only on its path', () async {
        await set(jar, 'https://example.org/', ['a=1; Path=/x']);
        expect(await header(jar, 'https://example.org/x/y'), 'a=1');
        expect(await header(jar, 'https://example.org/xy'), isNull);
        expect(await header(jar, 'https://example.org/'), isNull);
      });

      test('the default path is the directory of the response URL', () async {
        await set(jar, 'https://example.org/api/login', ['a=1']);
        expect(await header(jar, 'https://example.org/api/books'), 'a=1');
        expect(await header(jar, 'https://example.org/other'), isNull);
      });

      test('a non-HTTPS url gets nothing', () async {
        await set(jar, 'https://example.org/', ['a=1']);
        expect(await jar.headersFor(_u('http://example.org/')), isEmpty);
      });

      test(
        'a cookie replaces the one of the same name, domain and path',
        () async {
          await set(jar, 'https://example.org/', ['a=1']);
          now = now.add(const Duration(minutes: 1));
          await set(jar, 'https://example.org/', ['a=2']);
          expect(await header(jar, 'https://example.org/'), 'a=2');
          expect((await rows()).length, 1);
        },
      );

      test('a replacing cookie keeps the creation time', () async {
        await set(jar, 'https://example.org/', ['a=1', 'b=1']);
        now = now.add(const Duration(minutes: 1));
        await set(jar, 'https://example.org/', ['a=2']);
        // a was created first, so it still goes first.
        expect(await header(jar, 'https://example.org/'), 'a=2; b=1');
      });

      test('same name on another path or domain is another cookie', () async {
        await set(jar, 'https://api.example.org/', [
          'a=1; Path=/',
          'a=2; Path=/x',
          'a=3; Domain=example.org; Path=/',
        ]);
        expect((await rows()).length, 3);
      });

      test(
        'a Domain cookie replaces the host-only one of the same host',
        () async {
          await set(jar, 'https://example.org/', [
            'a=1; Path=/',
            'a=3; Domain=example.org; Path=/',
          ]);
          expect((await rows()).single['host_only'], 0);
        },
      );

      test(
        'malformed and refused cookies are ignored, the rest are kept',
        () async {
          await set(jar, 'https://example.org/', [
            'garbage',
            'bad=1; Domain=evil.net',
            'ok=1',
            '__Host-x=1',
            '=1',
          ]);
          expect(await header(jar, 'https://example.org/'), 'ok=1');
        },
      );

      test(
        'only the first cookieMaxPerResponse Set-Cookie lines are read',
        () async {
          await set(jar, 'https://example.org/', [
            for (var i = 0; i < cookieMaxPerResponse + 5; i++) 'c$i=1',
          ]);
          // Per-host limit 50 also applies; the point is the extra five are not
          // even considered.
          final names = (await jar.readForHost(_u('https://example.org/')))
              .map((c) => c.name)
              .toSet();
          expect(names, isNot(contains('c${cookieMaxPerResponse + 1}')));
        },
      );

      test('a response without Set-Cookie changes nothing', () async {
        jar.onResponse(_u('https://example.org/'), 200, {
          'x': ['y'],
        });
        await jar.flush();
        expect(await rows(), isEmpty);
      });

      test('Secure and HttpOnly and SameSite are stored', () async {
        await set(jar, 'https://example.org/', [
          'a=1; Secure; HttpOnly; SameSite=Strict',
        ]);
        final r = (await rows()).single;
        expect((r['secure'], r['http_only'], r['same_site']), (1, 1, 'strict'));
        // And not enforced: it is sent.
        expect(await header(jar, 'https://example.org/'), 'a=1');
      });
    });

    group('ordering', () {
      test('longer paths first, then earlier creation', () async {
        await set(jar, 'https://example.org/', ['a=1; Path=/']);
        now = now.add(const Duration(seconds: 1));
        await set(jar, 'https://example.org/', ['b=2; Path=/x/y']);
        now = now.add(const Duration(seconds: 1));
        await set(jar, 'https://example.org/', ['c=3; Path=/']);
        now = now.add(const Duration(seconds: 1));
        await set(jar, 'https://example.org/', ['d=4; Path=/x']);
        expect(
          await header(jar, 'https://example.org/x/y/z'),
          'b=2; d=4; a=1; c=3',
        );
      });

      test('compareForSending is stable on ties', () {
        final a = _accept('a=1', 'https://example.org/')!;
        final b = _accept('b=1', 'https://example.org/')!;
        expect(compareForSending(a, b), lessThan(0));
        expect(compareForSending(b, a), greaterThan(0));
      });
    });

    group('expiry and deletion', () {
      test('a cookie is not sent after it expires', () async {
        await set(jar, 'https://example.org/', ['a=1; Max-Age=60']);
        now = now.add(const Duration(seconds: 59));
        expect(await header(jar, 'https://example.org/'), 'a=1');
        now = now.add(const Duration(seconds: 1));
        expect(await header(jar, 'https://example.org/'), isNull);
        await jar.flush();
        expect(await rows(), isEmpty);
      });

      test('Max-Age=0 deletes the cookie of the same key', () async {
        await set(jar, 'https://example.org/', ['a=1', 'b=1']);
        await set(jar, 'https://example.org/', ['a=; Max-Age=0']);
        expect(await header(jar, 'https://example.org/'), 'b=1');
        expect((await rows()).length, 1);
      });

      test('a past Expires deletes the cookie', () async {
        await set(jar, 'https://example.org/', ['a=1']);
        await set(jar, 'https://example.org/', [
          'a=1; Expires=Thu, 01 Jan 1970 00:00:01 GMT',
        ]);
        expect(await header(jar, 'https://example.org/'), isNull);
      });

      test('deletion needs the same domain and path', () async {
        await set(jar, 'https://example.org/', ['a=1; Path=/x']);
        await set(jar, 'https://example.org/', ['a=; Max-Age=0; Path=/']);
        expect(await header(jar, 'https://example.org/x'), 'a=1');
        await set(jar, 'https://example.org/', ['a=; Max-Age=0; Path=/x']);
        expect(await header(jar, 'https://example.org/x'), isNull);
      });

      test('a refused deletion changes nothing', () async {
        await set(jar, 'https://api.example.org/', ['a=1; Domain=example.org']);
        await set(jar, 'https://evil.net/', [
          'a=; Max-Age=0; Domain=example.org',
        ]);
        expect(await header(jar, 'https://example.org/'), 'a=1');
      });

      test(
        'a session cookie persists but only for the session lifetime',
        () async {
          await set(jar, 'https://example.org/', ['s=1']);
          expect((await rows()).single['session'], 1);
          now = now.add(cookieSessionLifetime - const Duration(minutes: 1));
          expect(await header(jar, 'https://example.org/'), 's=1');
          now = now.add(const Duration(minutes: 1));
          expect(await header(jar, 'https://example.org/'), isNull);
        },
      );

      test('a persistent cookie is stored with its cut expiry', () async {
        await set(jar, 'https://example.org/', ['a=1; Max-Age=99999999999']);
        expect(
          (await rows()).single['expires_us'],
          _t0.add(cookieMaxLifetime).microsecondsSinceEpoch,
        );
      });
    });

    group('limits and eviction', () {
      test('per host: the least recently used goes first', () async {
        final s = open(limits: const CookieLimits(perHost: 3));
        final j = s.jarFor('q');
        for (final n in ['a', 'b', 'c']) {
          await set(j, 'https://example.org/', ['$n=1; Path=/$n']);
          now = now.add(const Duration(seconds: 1));
        }
        // Using a makes it the most recently used; b is now the oldest.
        now = now.add(cookieLastAccessGranularity);
        expect(await header(j, 'https://example.org/a'), 'a=1');
        await set(j, 'https://example.org/', ['d=1; Path=/d']);
        final names = (await j.readForHost(_u('https://example.org/')))
            .map((c) => c.name)
            .toSet();
        expect((await rows('q')).map((r) => r['name']).toSet(), {
          'a',
          'c',
          'd',
        });
        expect(names, isEmpty, reason: 'paths /a /c /d do not match /');
      });

      test('per host: expired cookies are evicted before live ones', () async {
        final s = open(limits: const CookieLimits(perHost: 3));
        final j = s.jarFor('q');
        await set(j, 'https://example.org/', ['old=1; Max-Age=10']);
        await set(j, 'https://example.org/', ['a=1', 'b=1']);
        now = now.add(const Duration(seconds: 11));
        await set(j, 'https://example.org/', ['c=1']);
        final names = (await j.readForHost(_u('https://example.org/')))
            .map((c) => c.name)
            .toSet();
        expect(names, {'a', 'b', 'c'});
      });

      test('the cookie just stored is never the one evicted', () async {
        final s = open(limits: const CookieLimits(perHost: 1));
        final j = s.jarFor('q');
        await set(j, 'https://example.org/', ['a=1']);
        await set(j, 'https://example.org/', ['b=1']);
        expect(await header(j, 'https://example.org/'), 'b=1');
        expect((await rows('q')).length, 1);
      });

      test('another host does not count against a host', () async {
        final s = open(limits: const CookieLimits(perHost: 2));
        final j = s.jarFor('q');
        await set(j, 'https://example.org/', ['a=1', 'b=1']);
        await set(j, 'https://example.net/', ['a=1', 'b=1']);
        expect((await rows('q')).length, 4);
      });

      test('Domain cookies of one site count together per Domain', () async {
        final s = open(limits: const CookieLimits(perHost: 2));
        final j = s.jarFor('q');
        for (final sub in ['a', 'b', 'c', 'd']) {
          await set(j, 'https://$sub.example.org/', [
            'k$sub=1; Domain=example.org',
          ]);
          now = now.add(const Duration(seconds: 1));
        }
        expect((await rows('q')).length, 2);
      });

      test('per plugin count', () async {
        final s = open(limits: const CookieLimits(perPlugin: 5, perHost: 50));
        final j = s.jarFor('q');
        for (var i = 0; i < 8; i++) {
          await set(j, 'https://h$i.example.org/', ['a=1']);
          now = now.add(const Duration(seconds: 1));
        }
        final r = await rows('q');
        expect(r.length, 5);
        // The oldest three went.
        expect(r.map((x) => x['domain']), isNot(contains('h0.example.org')));
        expect(r.map((x) => x['domain']), contains('h7.example.org'));
      });

      test('total bytes', () async {
        final s = open(
          limits: const CookieLimits(
            maxBytes: 3 * (cookieEntryOverheadBytes + 300),
          ),
        );
        final j = s.jarFor('q');
        for (var i = 0; i < 6; i++) {
          await set(j, 'https://example.org/', ['c$i=${'x' * 150}']);
          now = now.add(const Duration(seconds: 1));
        }
        final r = await rows('q');
        expect(r.length, lessThan(6));
        final bytes = r.fold<int>(
          0,
          (sum, x) => sum + (x['size_bytes']! as int),
        );
        expect(bytes, lessThanOrEqualTo(3 * (cookieEntryOverheadBytes + 300)));
        expect((await header(j, 'https://example.org/'))!, contains('c5='));
      });

      test('a hostile server cannot grow the table without bound', () async {
        for (var i = 0; i < 1000; i++) {
          jar.onResponse(_u('https://s$i.example.org/'), 200, {
            'set-cookie': ['a=${'v' * 1000}; Domain=example.org'],
          });
        }
        await jar.flush();
        final r = await rows('p');
        expect(r.length, lessThanOrEqualTo(cookieMaxPerHost));
      });

      test('the header is bounded', () async {
        final s = open(limits: const CookieLimits(perHost: 100));
        final j = s.jarFor('q');
        await set(j, 'https://example.org/', [
          for (var i = 0; i < 10; i++) 'c$i=${'x' * 3000}',
        ]);
        final h = (await header(j, 'https://example.org/'))!;
        expect(h.length, lessThanOrEqualTo(cookieMaxHeaderBytes));
        expect(h, startsWith('c0='));
      });
    });

    group('persistence', () {
      late Directory dir;
      late File file;

      setUp(() {
        dir = Directory.systemTemp.createTempSync('golpo_cookie_jar');
        file = File('${dir.path}/library.db');
      });
      tearDown(() => dir.deleteSync(recursive: true));

      test('cookies survive reopening the database', () async {
        var fileDb = LibraryDatabase(NativeDatabase(file));
        await migrate(fileDb);
        var s = PluginCookieStore(fileDb, clock: () => now);
        var j = s.jarFor('p');
        await set(j, 'https://example.org/', [
          'persist=1; Max-Age=86400; Secure; HttpOnly; SameSite=Lax',
          'sess=2',
          'wide=3; Domain=example.org; Path=/a',
        ]);
        await fileDb.close();

        fileDb = LibraryDatabase(NativeDatabase(file));
        addTearDown(fileDb.close);
        now = now.add(const Duration(hours: 2));
        s = PluginCookieStore(fileDb, clock: () => now);
        j = s.jarFor('p');
        expect(await header(j, 'https://example.org/'), 'persist=1; sess=2');
        expect(await header(j, 'https://api.example.org/a'), 'wide=3');
        final all = await j.readForHost(_u('https://example.org/a'));
        final persist = all.firstWhere((c) => c.name == 'persist');
        expect(persist.secure, isTrue);
        expect(persist.httpOnly, isTrue);
        expect(persist.sameSite, 'lax');
        expect(persist.session, isFalse);
        expect(all.firstWhere((c) => c.name == 'sess').session, isTrue);
      });

      test(
        'cookies that expired while the app was closed are dropped',
        () async {
          var fileDb = LibraryDatabase(NativeDatabase(file));
          await migrate(fileDb);
          var j = PluginCookieStore(fileDb, clock: () => now).jarFor('p');
          await set(j, 'https://example.org/', ['a=1; Max-Age=60', 'b=1']);
          await fileDb.close();

          fileDb = LibraryDatabase(NativeDatabase(file));
          addTearDown(fileDb.close);
          now = now.add(const Duration(hours: 1));
          j = PluginCookieStore(fileDb, clock: () => now).jarFor('p');
          expect(await header(j, 'https://example.org/'), 'b=1');
          await j.flush();
          final left = await fileDb
              .customSelect('SELECT name FROM plugin_cookies')
              .get();
          expect(left.map((r) => r.read<String>('name')), ['b']);
        },
      );

      test('a new jar over the same database sees flushed cookies', () async {
        await set(jar, 'https://example.org/', ['a=1']);
        final other = open().jarFor('p');
        expect(await header(other, 'https://example.org/'), 'a=1');
      });

      test('a failing database does not fail requests', () async {
        await db.customStatement('DROP TABLE plugin_cookies');
        final j = open().jarFor('p');
        await set(j, 'https://example.org/', ['a=1']);
        expect(await header(j, 'https://example.org/'), 'a=1');
        expect(j.writeFailures, greaterThan(0));
      });

      test(
        'the last use time is written at most once per granularity',
        () async {
          await set(jar, 'https://example.org/', ['a=1']);
          final created = (await rows()).single['last_access_us']! as int;
          now = now.add(const Duration(minutes: 5));
          await header(jar, 'https://example.org/');
          await jar.flush();
          expect((await rows()).single['last_access_us'], created);
          now = now.add(cookieLastAccessGranularity);
          await header(jar, 'https://example.org/');
          await jar.flush();
          expect(
            (await rows()).single['last_access_us'],
            now.microsecondsSinceEpoch,
          );
        },
      );
    });

    group('concurrency', () {
      test(
        'two responses setting the same cookie leave the later one',
        () async {
          jar.onResponse(_u('https://example.org/'), 200, {
            'set-cookie': ['a=first'],
          });
          jar.onResponse(_u('https://example.org/'), 200, {
            'set-cookie': ['a=second'],
          });
          // Before the jar finished loading: the order still holds.
          expect(await header(jar, 'https://example.org/'), 'a=second');
          await jar.flush();
          final r = await rows();
          expect(r.length, 1);
          expect(r.single['value'], 'second');
        },
      );

      test(
        'the same cookie from many interleaved responses ends consistent',
        () async {
          await Future.wait([
            for (var i = 0; i < 20; i++)
              Future(() {
                jar.onResponse(_u('https://example.org/'), 200, {
                  'set-cookie': ['a=v$i', 'n$i=1'],
                });
              }),
          ]);
          await jar.flush();
          final inMemory = await header(jar, 'https://example.org/');
          final fresh = open().jarFor('p');
          expect(await header(fresh, 'https://example.org/'), inMemory);
          expect(inMemory, contains('a=v19'));
        },
      );

      test(
        'a header request after a response in the same hop chain sees it',
        () async {
          jar.onResponse(_u('https://example.org/login'), 302, {
            'set-cookie': ['sid=1'],
          });
          expect(await header(jar, 'https://example.org/home'), 'sid=1');
        },
      );
    });

    group('isolation', () {
      test('another plugin never sees a cookie', () async {
        final a = store.jarFor('a');
        final b = store.jarFor('b');
        await set(a, 'https://example.org/', ['sid=$_secret']);
        expect(await header(b, 'https://example.org/'), isNull);
        expect(await b.readForHost(_u('https://example.org/')), isEmpty);
        // Nor after a restart.
        final restarted = open();
        expect(
          await header(restarted.jarFor('b'), 'https://example.org/'),
          isNull,
        );
        expect(
          await header(restarted.jarFor('a'), 'https://example.org/'),
          'sid=$_secret',
        );
      });

      test('the same cookie of two plugins are two rows', () async {
        await set(store.jarFor('a'), 'https://example.org/', ['sid=1']);
        await set(store.jarFor('b'), 'https://example.org/', ['sid=2']);
        expect((await rows()).length, 2);
        expect(
          await header(store.jarFor('a'), 'https://example.org/'),
          'sid=1',
        );
        expect(
          await header(store.jarFor('b'), 'https://example.org/'),
          'sid=2',
        );
      });

      test('limits are per plugin', () async {
        final s = open(limits: const CookieLimits(perPlugin: 2));
        await set(s.jarFor('a'), 'https://example.org/', ['x=1', 'y=1']);
        await set(s.jarFor('b'), 'https://example.org/', ['x=1', 'y=1']);
        expect((await rows()).length, 4);
      });

      test('clear and delete touch one plugin only', () async {
        await set(store.jarFor('a'), 'https://example.org/', ['x=1']);
        await set(store.jarFor('b'), 'https://example.org/', ['x=1']);
        expect(await store.deleteForPlugin('a'), 1);
        expect((await rows()).single['plugin_id'], 'b');
        expect(await store.jarFor('b').clear(), 1);
        expect(await rows(), isEmpty);
      });

      test('a plugin id that looks like SQL is just an id', () async {
        final j = store.jarFor("x' OR '1'='1");
        await set(j, 'https://example.org/', ['a=1']);
        await set(store.jarFor('victim'), 'https://example.org/', ['v=1']);
        expect(await header(j, 'https://example.org/'), 'a=1');
      });
    });

    group('combining with a plugin-set Cookie header', () {
      test(
        'jar cookies are appended, a name the plugin set is not repeated',
        () {
          expect(joinCookieHeaders('a=1', 'b=2'), 'a=1; b=2');
          expect(joinCookieHeaders('a=1; c=3', 'a=2; b=2'), 'a=1; c=3; b=2');
          expect(joinCookieHeaders('a=1', 'a=2'), 'a=1');
          expect(joinCookieHeaders('', 'a=2'), 'a=2');
          expect(joinCookieHeaders(' a = 1 ', 'a=2; b=3'), ' a = 1 ; b=3');
          expect(joinCookieHeaders('A=1', 'a=2'), 'A=1; a=2');
        },
      );
    });

    group('sign-in, sign-out and removal', () {
      test('setFromSignIn validates like Set-Cookie', () async {
        final kept = await jar.setFromSignIn(_u('https://api.example.org/in'), [
          const CapturedCookie(name: 'session', value: _secret),
          const CapturedCookie(
            name: 'wide',
            value: 'w',
            domain: '.example.org',
            path: '/',
            secure: true,
          ),
          const CapturedCookie(name: 'evil', value: 'e', domain: 'evil.net'),
          const CapturedCookie(name: 'tld', value: 'e', domain: 'org'),
          const CapturedCookie(
            name: 'sib',
            value: 'e',
            domain: 'cdn.example.org',
          ),
          const CapturedCookie(name: '__Host-x', value: '1'),
          const CapturedCookie(name: 'bad name', value: '1'),
          CapturedCookie(
            name: 'old',
            value: '1',
            expires: _t0.subtract(const Duration(days: 1)),
          ),
          CapturedCookie(
            name: 'dated',
            value: '1',
            expires: _t0.add(const Duration(days: 3)),
          ),
        ]);
        expect(kept, 3);
        expect(
          await header(jar, 'https://api.example.org/x'),
          'dated=1; session=$_secret; wide=w',
        );
        expect(await header(jar, 'https://cdn.example.org/'), 'wide=w');
        await jar.flush();
        expect((await rows()).length, 3);
        expect(
          secrets
              .matcherFor('p')
              .hasMatch('x $_secret y', RedactionWork(10000)),
          isTrue,
        );
      });

      test('clear with a host removes that site only', () async {
        await set(jar, 'https://api.example.org/', [
          'a=1',
          'b=1; Domain=example.org',
        ]);
        await set(jar, 'https://example.net/', ['c=1']);
        expect(await jar.clear(host: 'example.org'), 2);
        expect(await header(jar, 'https://api.example.org/'), isNull);
        expect(await header(jar, 'https://example.net/'), 'c=1');
        expect((await rows()).length, 1);
      });

      test(
        'clear of a subdomain keeps unrelated cookies, takes the Domain one',
        () async {
          await set(jar, 'https://example.org/', [
            'top=1',
            'wide=1; Domain=example.org',
          ]);
          expect(await jar.clear(host: 'api.example.org'), 1);
          expect(await header(jar, 'https://example.org/'), 'top=1');
        },
      );

      test('clear of a host that is not a host name does nothing', () async {
        await set(jar, 'https://example.org/', ['a=1']);
        expect(await jar.clear(host: 'not a host'), 0);
        expect(await header(jar, 'https://example.org/'), 'a=1');
      });

      test('clear without a host empties the jar', () async {
        await set(jar, 'https://example.org/', ['a=1']);
        await set(jar, 'https://example.net/', ['a=1']);
        expect(await jar.clear(), 2);
        expect(await rows(), isEmpty);
      });

      test(
        'deleteForPlugin wipes the rows even before the jar was used',
        () async {
          await set(store.jarFor('gone'), 'https://example.org/', ['a=1']);
          final fresh = open();
          expect(await fresh.deleteForPlugin('gone'), 1);
          expect(await rows('gone'), isEmpty);
          expect(
            await header(fresh.jarFor('gone'), 'https://example.org/'),
            isNull,
          );
        },
      );

      test('cookies stay gone after reinstall under the same id', () async {
        await set(jar, 'https://example.org/', ['a=1']);
        await store.deleteForPlugin('p');
        await set(jar, 'https://example.org/', ['b=1']);
        expect(await header(open().jarFor('p'), 'https://example.org/'), 'b=1');
      });
    });

    group('secrets and printing', () {
      bool hidden(String plugin, String text) =>
          secrets.matcherFor(plugin).hasMatch(text, RedactionWork(100000));

      test('stored values are registered', () async {
        await set(jar, 'https://example.org/', ['a=$_secret']);
        expect(hidden('p', 'log $_secret'), isTrue);
        expect(hidden('other', 'log $_secret'), isFalse);
      });

      test('attached values and the whole header are registered', () async {
        await set(jar, 'https://example.org/', [
          'a=${_secret}A',
          'b=${_secret}B',
        ]);
        final fresh = PluginCookieStore(db, clock: () => now, secrets: secrets);
        secrets.clearPlugin('p');
        expect(hidden('p', '${_secret}A'), isFalse);
        final j = fresh.jarFor('p');
        await header(j, 'https://example.org/');
        expect(hidden('p', 'x ${_secret}A'), isTrue);
        expect(hidden('p', 'x ${_secret}B'), isTrue);
        expect(hidden('p', 'Cookie: a=${_secret}A; b=${_secret}B'), isTrue);
      });

      test('toString shows no value', () async {
        await set(jar, 'https://example.org/', ['a=$_secret']);
        final read = await jar.readForHost(_u('https://example.org/'));
        for (final text in [
          jar.toString(),
          store.toString(),
          read.single.toString(),
          _accept('a=$_secret', 'https://example.org/').toString(),
          const CapturedCookie(name: 'a', value: _secret).toString(),
        ]) {
          expect(text, isNot(contains(_secret)));
        }
        expect(read.single.toString(), contains('a'));
        expect(read.single.toString(), contains('example.org'));
      });
    });

    group('migration', () {
      test(
        'version 3 with data becomes version 4 and keeps the data',
        () async {
          final old = LibraryDatabase(NativeDatabase.memory());
          addTearDown(old.close);
          final steps = pluginLibraryFeature().steps;
          expect(steps.map((s) => s.toVersion).take(4), [1, 2, 3, 4]);
          expect(steps[3].name, pluginCookiesStepName);
          for (final step in steps.take(3)) {
            await step.apply(_Ctx(old));
          }
          await old.customStatement(
            'INSERT INTO plugin_logs (plugin_id, time_us, level, message, '
            'from_host, size_bytes) VALUES (?, ?, ?, ?, ?, ?)',
            ['p', 1, 'info', 'hello', 0, 70],
          );
          await old.customStatement(
            'INSERT INTO plugin_kv (plugin_id, key, value, size_bytes) '
            'VALUES (?, ?, ?, ?)',
            ['p', 'k', '{"v":1}', 80],
          );
          await steps[3].apply(_Ctx(old));

          expect(
            (await old.customSelect('SELECT message FROM plugin_logs').get())
                .single
                .read<String>('message'),
            'hello',
          );
          expect(
            (await old.customSelect('SELECT value FROM plugin_kv').get()).single
                .read<String>('value'),
            '{"v":1}',
          );
          final upgraded = PluginCookieStore(old, clock: () => now).jarFor('p');
          await set(upgraded, 'https://example.org/', ['a=1']);
          expect(await header(upgraded, 'https://example.org/'), 'a=1');
        },
      );

      test('the feature lists plugin_cookies under the plugin prefix', () {
        expect(pluginLibraryFeature().tables, contains('plugin_cookies'));
      });
    });
  });

  group('through the real client', () {
    late HttpsHarness h;
    late LibraryDatabase db;
    late InMemorySecretRegistry secrets;
    late PluginCookieStore store;

    setUp(() async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      h = await HttpsHarness.start();
      db = LibraryDatabase(NativeDatabase.memory());
      for (final step in pluginLibraryFeature().steps) {
        await step.apply(_Ctx(db));
      }
      secrets = InMemorySecretRegistry();
      store = PluginCookieStore(db, secrets: secrets);
    });
    tearDown(() async {
      await h.close();
      await db.close();
    });

    PluginFetchService fetcher(String id, {List<String>? allow}) =>
        PluginFetchService(
          pluginId: id,
          client: h.client(
            allow ?? ['example.org', 'api.example.org', 'cdn.example.org'],
          ),
          appVersion: '1.0.0',
          secrets: secrets,
          hooks: store.jarFor(id),
          resultLimitBytes: null,
        );

    Future<Map<String, Object?>> get(
      PluginFetchService f,
      String url, {
      Map<String, String> headers = const {},
    }) => f.fetch([
      url,
      if (headers.isNotEmpty) {'headers': headers},
    ], HostCallCancellation());

    void setsCookie(String url, List<String> lines, {String body = 'ok'}) =>
        h.on(url, (r) {
          for (final l in lines) {
            r.response.headers.add('set-cookie', l);
          }
          r.response.write(body);
          return r.response.close();
        });

    test('a cookie set on one request is sent on the next', () async {
      setsCookie('https://api.example.org/login', [
        'sid=$_secret; Path=/; Secure; HttpOnly',
      ]);
      h.ok('https://api.example.org/data', 'data');
      final f = fetcher('p');
      await get(f, 'https://api.example.org/login');
      await get(f, 'https://api.example.org/data');
      expect(h.requests.first.header('cookie'), isNull);
      expect(h.requests.last.header('cookie'), 'sid=$_secret');
    });

    test('Set-Cookie never reaches plugin code', () async {
      setsCookie('https://api.example.org/login', ['sid=$_secret', 'two=2']);
      final result = await get(fetcher('p'), 'https://api.example.org/login');
      final headers = result['headers']! as Map<String, Object?>;
      expect(
        headers.keys.map((k) => k.toLowerCase()),
        isNot(contains('set-cookie')),
      );
      expect(
        headers.keys.map((k) => k.toLowerCase()),
        isNot(contains('set-cookie2')),
      );
      expect(result.toString(), isNot(contains(_secret)));
    });

    test('a cookie set during a redirect is sent on the next hop', () async {
      h.on('https://api.example.org/login', (r) {
        r.response
          ..statusCode = 302
          ..headers.add('set-cookie', 'sid=$_secret; Path=/')
          ..headers.set('location', '/home');
        return r.response.close();
      });
      h.ok('https://api.example.org/home', 'home');
      await get(fetcher('p'), 'https://api.example.org/login');
      expect(h.requests.last.path, '/home');
      expect(h.requests.last.header('cookie'), 'sid=$_secret');
    });

    test(
      'a host-only cookie is not sent to another allowlisted host',
      () async {
        setsCookie('https://api.example.org/login', ['sid=$_secret']);
        h.ok('https://cdn.example.org/file', 'f');
        final f = fetcher('p');
        await get(f, 'https://api.example.org/login');
        await get(f, 'https://cdn.example.org/file');
        expect(h.requests.last.host, 'cdn.example.org');
        expect(h.requests.last.header('cookie'), isNull);
      },
    );

    test('a Domain cookie is sent to a sibling allowlisted host', () async {
      setsCookie('https://api.example.org/login', [
        'sid=$_secret; Domain=example.org',
      ]);
      h.ok('https://cdn.example.org/file', 'f');
      final f = fetcher('p');
      await get(f, 'https://api.example.org/login');
      await get(f, 'https://cdn.example.org/file');
      expect(h.requests.last.header('cookie'), 'sid=$_secret');
    });

    test(
      'a sibling Domain is refused, so another host never gets it',
      () async {
        setsCookie('https://api.example.org/login', [
          'sid=$_secret; Domain=cdn.example.org',
        ]);
        h.ok('https://cdn.example.org/file', 'f');
        final f = fetcher('p');
        await get(f, 'https://api.example.org/login');
        await get(f, 'https://cdn.example.org/file');
        expect(h.requests.last.header('cookie'), isNull);
      },
    );

    test('a cross-host redirect drops the plugin cookie, the jar supplies '
        'what matches the new host', () async {
      setsCookie('https://cdn.example.org/seed', ['cdn=1']);
      h.redirect('https://api.example.org/go', 'https://cdn.example.org/file');
      h.ok('https://cdn.example.org/file', 'f');
      final f = fetcher('p');
      await get(f, 'https://cdn.example.org/seed');
      await get(f, 'https://api.example.org/go', headers: {'Cookie': 'mine=1'});
      expect(h.requests[1].header('cookie'), 'mine=1');
      expect(h.requests.last.header('cookie'), 'cdn=1');
    });

    test('a plugin-set Cookie header is combined with the jar', () async {
      setsCookie('https://api.example.org/login', ['jar=1', 'both=jar']);
      h.ok('https://api.example.org/data', 'data');
      final f = fetcher('p');
      await get(f, 'https://api.example.org/login');
      await get(
        f,
        'https://api.example.org/data',
        headers: {'Cookie': 'both=plugin; mine=2'},
      );
      expect(h.requests.last.header('cookie'), 'both=plugin; mine=2; jar=1');
    });

    test('plugin B does not get plugin A\'s cookie', () async {
      setsCookie('https://example.org/login', ['sid=$_secret']);
      h.ok('https://example.org/', 'home');
      await get(fetcher('a'), 'https://example.org/login');
      await get(fetcher('b'), 'https://example.org/');
      expect(h.requests.last.header('cookie'), isNull);
      await get(fetcher('a'), 'https://example.org/');
      expect(h.requests.last.header('cookie'), 'sid=$_secret');
    });

    test('cookie values are registered as secrets for the plugin', () async {
      setsCookie('https://example.org/login', ['sid=$_secret']);
      await get(fetcher('p'), 'https://example.org/login');
      expect(
        secrets.matcherFor('p').hasMatch('x $_secret', RedactionWork(10000)),
        isTrue,
      );
    });

    test('a deleted cookie is no longer sent', () async {
      setsCookie('https://example.org/login', ['sid=1']);
      setsCookie('https://example.org/logout', ['sid=; Max-Age=0']);
      h.ok('https://example.org/data', 'd');
      final f = fetcher('p');
      await get(f, 'https://example.org/login');
      await get(f, 'https://example.org/logout');
      await get(f, 'https://example.org/data');
      expect(h.requests.last.header('cookie'), isNull);
    });
  });
}
