import 'package:golpo_bdd/plugin_package_fixture.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

const _account = ['account', 'search'];
const _store = ['*.mockstore.test'];
const _inconsistent = 'manifest.inconsistent-permissions';
const _invalid = 'manifest.invalid-permission';

/// The baseline fixture manifest with [capabilities] and permissions
/// replaced. [signIn] is left out when [absent], and written as given
/// otherwise (a JSON `null` included).
Map<String, Object?> manifest({
  List<String> capabilities = _account,
  List<String> network = _store,
  Object? signIn,
  bool absent = false,
}) => PluginPackageFixture.valid().withManifest({
  'capabilities': capabilities,
  'permissions': {
    'network': network,
    if (!absent) 'signIn': signIn,
    'secureStorage': true,
  },
}).manifestJson();

ManifestParseResult validate(Map<String, Object?> json) =>
    validateManifest(json);

/// The errors as (code, field, value) triples, for exact comparison.
List<(String, String?, String?)> triples(ManifestParseResult r) => [
  for (final e in r.errors) (e.codeName, e.field, e.value),
];

/// Only the errors about `permissions.signIn`.
List<(String, String?, String?)> signInErrors(ManifestParseResult r) => [
  for (final t in triples(r))
    if (t.$2 != null && t.$2!.startsWith('permissions.signIn')) t,
];

void main() {
  group('spec scenarios', () {
    test('Account plugin with sign-in domains', () {
      final r = validate(manifest(signIn: ['login.mockstore.test']));
      expect(r.errors, isEmpty);
      expect(r.manifest!.permissions.signInDomains, ['login.mockstore.test']);
    });

    test('Account plugin without sign-in domains', () {
      final r = validate(manifest(absent: true));
      expect(triples(r), [(_inconsistent, 'permissions.signIn', null)]);
    });

    test('Sign-in domain outside the network permissions', () {
      final r = validate(
        manifest(network: ['librivox.org'], signIn: ['accounts.example.com']),
      );
      expect(triples(r), [
        (_invalid, 'permissions.signIn[0]', 'accounts.example.com'),
      ]);
    });

    test('Sign-in domains without account', () {
      final r = validate(
        manifest(
          capabilities: ['search'],
          network: ['login.example.com'],
          signIn: ['login.example.com'],
        ),
      );
      expect(triples(r), [(_inconsistent, 'permissions.signIn', null)]);
    });
  });

  group('PLG-117 fixture cases (mirrored; the JSON itself is run by '
      'golpo_plugin_host test/install/sign_in_fixtures_test.dart)', () {
    // name, network, signIn, capabilities, expected sign-in errors or the
    // recorded domains.
    final cases =
        <
          (
            String,
            List<String>,
            List<String>?,
            List<String>,
            Object, // List<String> recorded, or the error triple
          )
        >[
          (
            'account-with-sign-in',
            _store,
            ['login.mockstore.test'],
            _account,
            ['login.mockstore.test'],
          ),
          (
            'account-two-sign-in-hosts',
            ['*.mockstore.test', 'auth.mockstore.example'],
            ['login.mockstore.test', 'auth.mockstore.example'],
            _account,
            ['login.mockstore.test', 'auth.mockstore.example'],
          ),
          (
            'account-without-sign-in',
            _store,
            null,
            _account,
            (_inconsistent, 'permissions.signIn', null),
          ),
          (
            'account-empty-sign-in',
            _store,
            [],
            _account,
            (_inconsistent, 'permissions.signIn', null),
          ),
          (
            'sign-in-outside-network',
            ['librivox.org'],
            ['accounts.example.com'],
            _account,
            (_invalid, 'permissions.signIn[0]', 'accounts.example.com'),
          ),
          (
            'sign-in-without-account',
            ['login.example.com'],
            ['login.example.com'],
            ['search'],
            (_inconsistent, 'permissions.signIn', null),
          ),
          (
            'sign-in-wildcard',
            _store,
            ['*.mockstore.test'],
            _account,
            (_invalid, 'permissions.signIn[0]', '*.mockstore.test'),
          ),
          (
            'sign-in-public-suffix',
            _store,
            ['*.com'],
            _account,
            (_invalid, 'permissions.signIn[0]', '*.com'),
          ),
          (
            'sign-in-with-scheme',
            _store,
            ['https://login.mockstore.test/signin'],
            _account,
            (
              _invalid,
              'permissions.signIn[0]',
              'https://login.mockstore.test/signin',
            ),
          ),
          (
            'sign-in-ip-literal',
            ['192.168.1.10'],
            ['192.168.1.10'],
            _account,
            (_invalid, 'permissions.signIn[0]', '192.168.1.10'),
          ),
        ];
    for (final (name, network, signIn, caps, expected) in cases) {
      test(name, () {
        final r = validate(
          manifest(
            capabilities: caps,
            network: network,
            signIn: signIn,
            absent: signIn == null,
          ),
        );
        if (expected is List<String>) {
          expect(r.errors, isEmpty);
          expect(r.manifest!.permissions.signInDomains, expected);
        } else {
          expect(r.manifest, isNull);
          expect(signInErrors(r), [expected]);
        }
      });
    }
  });

  group('required with account, forbidden without', () {
    test('a JSON null is treated as absent, as for every optional field', () {
      expect(triples(validate(manifest(signIn: null))), [
        (_inconsistent, 'permissions.signIn', null),
      ]);
      expect(
        validate(manifest(capabilities: ['search'], signIn: null)).errors,
        isEmpty,
      );
    });

    test('an empty list without account is a declaration and is refused', () {
      final r = validate(manifest(capabilities: ['search'], signIn: []));
      expect(triples(r), [(_inconsistent, 'permissions.signIn', null)]);
    });

    test('without account no entry is examined: one error only', () {
      final r = validate(
        manifest(capabilities: ['metadata'], signIn: ['*.com', 'evil.example']),
      );
      expect(triples(r), [(_inconsistent, 'permissions.signIn', null)]);
    });

    for (final caps in [
      ['search'],
      ['source'],
      ['metadata', 'progress-sync'],
      ['texts'],
    ]) {
      test('$caps without sign-in domains still validates unchanged', () {
        final json = manifest(capabilities: caps, absent: true);
        final r = validate(json);
        expect(r.errors, isEmpty);
        expect(r.manifest!.permissions.signIn, isNull);
        expect(r.manifest!.permissions.signInDomains, isEmpty);
        expect(r.manifest, parseManifestJson(json).manifest);
      });
    }

    test('the baseline fixture manifest is still valid', () {
      expect(
        validate(PluginPackageFixture.valid().manifestJson()).errors,
        isEmpty,
      );
    });

    test('a non-list or non-string entry is a structural error', () {
      expect(triples(validate(manifest(signIn: 'login.mockstore.test'))), [
        ('manifest.invalid-field', 'permissions.signIn', null),
      ]);
      expect(
        triples(validate(manifest(signIn: ['login.mockstore.test', 3, null]))),
        [
          ('manifest.invalid-field', 'permissions.signIn[1]', null),
          ('manifest.invalid-field', 'permissions.signIn[2]', null),
        ],
      );
    });

    test('the validator is one of the default validators, after network', () {
      final types = defaultManifestValidators.map((v) => v.runtimeType);
      expect(types.where((t) => t == SignInPermissionValidator), hasLength(1));
      expect(types.last, SignInPermissionValidator);
    });
  });

  group('entries must be exact host names', () {
    // Every entry here is refused with manifest.invalid-permission at
    // permissions.signIn[0], naming the entry as written. The network list
    // would cover the intended host wherever one is recognisable.
    const network = [
      '*.mockstore.test',
      'mockstore.test',
      'login.mockstore.test',
      '*.example.com',
      '*.github.io',
      'xn--bcher-kva.example',
    ];
    const refused = <String, String>{
      '': 'empty',
      '.': 'only a dot',
      ' ': 'whitespace only',
      '*.mockstore.test': 'a wildcard',
      '*': 'a bare wildcard',
      '*.com': 'a wildcard on a public suffix',
      '**.mockstore.test': 'a double star',
      'login.*.mockstore.test': 'an inner wildcard',
      'login*.mockstore.test': 'a partial wildcard',
      'https://login.mockstore.test': 'a scheme',
      'https://login.mockstore.test/signin': 'a scheme and path',
      '//login.mockstore.test': 'a scheme-relative URL',
      'login.mockstore.test/': 'a trailing slash',
      'login.mockstore.test/signin': 'a path',
      'login.mockstore.test:443': 'a port',
      'login.mockstore.test:': 'an empty port',
      'user@login.mockstore.test': 'userinfo',
      'login.mockstore.test@evil.example': 'userinfo in front of another host',
      'login.mockstore.test?x': 'a query',
      'login.mockstore.test#x': 'a fragment',
      'login%2Emockstore.test': 'a percent escape',
      r'login.mockstore.test\evil.example': 'a backslash',
      ' login.mockstore.test': 'leading whitespace',
      'login.mockstore.test ': 'trailing whitespace',
      'login.mockstore.test\n': 'a newline',
      'login.mockstore.test\t': 'a tab',
      'login\u0000.mockstore.test': 'a NUL',
      'login..mockstore.test': 'an empty label',
      '.login.mockstore.test': 'a leading dot',
      'login.mockstore.test..': 'two trailing dots',
      '-login.mockstore.test': 'a leading hyphen',
      'login-.mockstore.test': 'a trailing hyphen',
      'lo_gin.mockstore.test': 'an underscore',
      'ab--cd.mockstore.test': 'a reserved LDH label',
      'xn--abc.mockstore.test': 'an A-label that does not decode',
      'xn--bcher-kva.example.​': 'a zero-width space',
      'ｌｏｇｉｎ.mockstore.test': 'fullwidth letters',
      'BÜCHER.example': 'uppercase non-ASCII (never case-folded)',
      'login。mockstore.test': 'an ideographic full stop',
      '192.168.1.10': 'an IPv4 literal',
      '127.1': 'a shortened IPv4 literal',
      '2130706433': 'a decimal IPv4 literal',
      '0x7f.0.0.1': 'a hex IPv4 literal',
      '0177.0.0.1': 'an octal IPv4 literal',
      'login.mockstore.0x7f': 'a hex last label',
      'login.mockstore.123': 'a numeric last label',
      '[::1]': 'a bracketed IPv6 literal',
      '::1': 'an IPv6 literal',
      '[::ffff:127.0.0.1]': 'an IPv4-mapped IPv6 literal',
      'mockstore': 'a single label',
      'localhost': 'localhost',
      'login.localhost': 'a localhost subdomain',
      'printer.local': 'an mDNS name',
      'login.internal': 'a private-use name',
      'login.onion': 'an onion name',
      'com': 'a top-level domain',
      'co.uk': 'a multi-label public suffix',
      'github.io': 'a private public suffix',
    };
    for (final MapEntry(key: entry, value: what) in refused.entries) {
      test('${what.padRight(10)}: ${Uri.encodeComponent(entry)}', () {
        final r = validate(manifest(network: network, signIn: [entry]));
        expect(r.manifest, isNull);
        expect(signInErrors(r), [(_invalid, 'permissions.signIn[0]', entry)]);
      });
    }

    test('errors name each bad entry by its index', () {
      final r = validate(
        manifest(
          signIn: [
            'login.mockstore.test',
            'evil.example',
            'b.mockstore.test',
            '*',
          ],
        ),
      );
      expect(signInErrors(r), [
        (_invalid, 'permissions.signIn[1]', 'evil.example'),
        (_invalid, 'permissions.signIn[3]', '*'),
      ]);
    });

    test('a long entry is clipped in the error, never echoed whole', () {
      final long = '${'a' * 300}.mockstore.test';
      final r = validate(manifest(signIn: [long]));
      final error = r.errors.single;
      expect(error.field, 'permissions.signIn[0]');
      expect(error.value, '${'a' * 60}...');
      expect(error.detail.length, lessThan(200));
      expect(error.message, isNot(contains('a' * 61)));
    });
  });

  group('each entry must be matched by the network permissions', () {
    // network, sign-in entry, matched
    const cases = <(List<String>, String, bool)>[
      (['login.mockstore.test'], 'login.mockstore.test', true),
      (['*.mockstore.test'], 'login.mockstore.test', true),
      // The wildcard is single-level and does not cover its apex.
      (['*.mockstore.test'], 'mockstore.test', false),
      (['*.mockstore.test'], 'a.login.mockstore.test', false),
      (['*.mockstore.test', 'mockstore.test'], 'mockstore.test', true),
      (['*.login.mockstore.test'], 'login.mockstore.test', false),
      (['mockstore.test'], 'login.mockstore.test', false),
      (['login.mockstore.test'], 'mockstore.test', false),
      // Suffix and prefix tricks.
      (['mockstore.test'], 'evilmockstore.test', false),
      (['*.mockstore.test'], 'login.evilmockstore.test', false),
      (['login.mockstore.test'], 'login.mockstore.test.evil.example', false),
      (['login.mockstore.test'], 'xlogin.mockstore.test', false),
      // Normalisation applies to both sides.
      (['LOGIN.MockStore.test.'], 'login.mockstore.test', true),
      (['login.mockstore.test'], 'Login.MOCKSTORE.Test.', true),
      (['bücher.example'], 'xn--bcher-kva.example', true),
      (['xn--bcher-kva.example'], 'bücher.example', true),
      (['*.bücher.example'], 'login.xn--bcher-kva.example', true),
      // A look-alike is a different name.
      (['login.mockstore.test'], 'lоgin.mockstore.test', false),
      (['bücher.example'], 'bucher.example', false),
      // Invalid network entries match nothing.
      (['*.com'], 'login.example.com', false),
      (['*.co.uk'], 'login.example.co.uk', false),
      (['https://login.mockstore.test'], 'login.mockstore.test', false),
      ([], 'login.mockstore.test', false),
    ];
    for (final (network, entry, matched) in cases) {
      test('$network ${matched ? 'covers' : 'does not cover'} $entry', () {
        final r = validate(manifest(network: network, signIn: [entry]));
        if (matched) {
          expect(r.errors, isEmpty);
        } else {
          expect(signInErrors(r), [(_invalid, 'permissions.signIn[0]', entry)]);
        }
      });
    }

    test('the outside-network error says why', () {
      final r = validate(
        manifest(network: ['librivox.org'], signIn: ['accounts.example.com']),
      );
      expect(r.errors.single.detail, contains('network permission'));
    });
  });

  group('duplicates and count', () {
    test('entries equal after normalisation are refused as duplicates', () {
      final r = validate(
        manifest(
          network: ['*.mockstore.test', 'bücher.example'],
          signIn: [
            'login.mockstore.test',
            'LOGIN.mockstore.test.',
            'bücher.example',
            'xn--bcher-kva.example',
            'login.mockstore.test',
          ],
        ),
      );
      expect(signInErrors(r), [
        (_invalid, 'permissions.signIn[1]', 'LOGIN.mockstore.test.'),
        (_invalid, 'permissions.signIn[3]', 'xn--bcher-kva.example'),
        (_invalid, 'permissions.signIn[4]', 'login.mockstore.test'),
      ]);
      expect(r.errors.first.detail, contains('more than once'));
    });

    List<String> hosts(int n) => [
      for (var i = 0; i < n; i++) 'h$i.mockstore.test',
    ];

    test('the network limit (${DomainAllowlist.maxPatterns}) is reused', () {
      final ok = validate(manifest(signIn: hosts(DomainAllowlist.maxPatterns)));
      expect(ok.errors, isEmpty);
      expect(ok.manifest!.permissions.signInDomains, hosts(64));

      final tooMany = validate(
        manifest(signIn: hosts(DomainAllowlist.maxPatterns + 1)),
      );
      expect(triples(tooMany), [(_invalid, 'permissions.signIn', null)]);
    });
  });

  group('recorded for consent and the sign-in service', () {
    final json = manifest(
      network: ['*.mockstore.test', 'auth.bücher.example'],
      signIn: ['LOGIN.MockStore.test.', 'auth.bücher.example'],
    );

    test('canonical hosts in declared order', () {
      final m = validate(json).manifest!;
      expect(m.permissions.signInDomains, [
        'login.mockstore.test',
        'auth.xn--bcher-kva.example',
      ]);
      expect(SignInDomains.fromManifest(m).hosts, [
        'login.mockstore.test',
        'auth.xn--bcher-kva.example',
      ]);
    });

    test('the entries as written survive a round trip', () {
      final m = validate(json).manifest!;
      expect(m.permissions.signIn, [
        'LOGIN.MockStore.test.',
        'auth.bücher.example',
      ]);
      expect(m.toJson()['permissions'], json['permissions']);
      expect(PluginManifest.fromJson(m.toJson()).manifest, m);
    });

    test('the recorded lists are immutable', () {
      final m = validate(json).manifest!;
      expect(
        () => m.permissions.signInDomains.add('evil.example'),
        throwsUnsupportedError,
      );
      expect(
        () => m.permissions.signIn!.add('evil.example'),
        throwsUnsupportedError,
      );
      expect(
        () => SignInDomains.fromManifest(m).hosts.add('evil.example'),
        throwsUnsupportedError,
      );
    });

    test('an unvalidated model never records a non-host entry', () {
      final m = parseManifestJson(
        manifest(signIn: ['*.mockstore.test', 'https://x.test', '10.0.0.1']),
      ).manifest!;
      expect(m.permissions.signInDomains, isEmpty);
    });

    test('a manifest that does not validate yields no SignInDomains', () {
      for (final bad in [
        manifest(signIn: ['evil.example']),
        manifest(signIn: ['com']),
        manifest(absent: true),
        manifest(capabilities: ['search'], signIn: ['login.mockstore.test']),
        manifest(network: ['*.com'], signIn: ['login.mockstore.test']),
      ]) {
        final m = parseManifestJson(bad).manifest!;
        expect(() => SignInDomains.fromManifest(m), throwsArgumentError);
      }
    });

    test('a plugin without account gets sign-in domains allowing nothing', () {
      final m = validate(manifest(capabilities: ['search'], absent: true))
          .manifest!;
      final domains = SignInDomains.fromManifest(m);
      expect(domains.hosts, isEmpty);
      expect(domains.allowsUrl('https://librivox.org/'), isFalse);
      expect(SignInDomains.none.allowsHost('librivox.org'), isFalse);
    });
  });

  group('SignInDomains navigation check', () {
    final domains = SignInDomains.fromManifest(
      validate(
        manifest(
          network: ['*.mockstore.test', 'auth.bücher.example'],
          signIn: ['login.mockstore.test', 'auth.bücher.example'],
        ),
      ).manifest!,
    );

    const allowed = <String>[
      'https://login.mockstore.test',
      'https://login.mockstore.test/',
      'https://login.mockstore.test/signin?next=%2Fhome#top',
      'https://login.mockstore.test:443/signin',
      // Leading zeros in a port are allowed by WHATWG parsers too: still 443.
      'https://login.mockstore.test:0443/',
      'HTTPS://LOGIN.MockStore.TEST/signin',
      'https://login.mockstore.test./signin',
      'https://auth.xn--bcher-kva.example/',
      'https://auth.bücher.example/',
      'https://auth.b%C3%BCcher.example/',
      // What follows `#` or `?` is not the host.
      'https://login.mockstore.test/#@evil.example',
      'https://login.mockstore.test/?u=https://evil.example/',
      // A percent-encoded dot decodes to the same host, as in browsers.
      'https://login%2Emockstore.test/',
    ];
    const refused = <String>[
      '',
      'login.mockstore.test',
      '//login.mockstore.test/',
      'http://login.mockstore.test/',
      'wss://login.mockstore.test/',
      'ftp://login.mockstore.test/',
      'https:login.mockstore.test',
      'https:/login.mockstore.test',
      'https:///login.mockstore.test',
      'javascript:alert(1)',
      'data:text/html,<h1>login.mockstore.test</h1>',
      'about:blank',
      'file:///login.mockstore.test',
      'blob:https://login.mockstore.test/1',
      // Other ports.
      'https://login.mockstore.test:8443/',
      'https://login.mockstore.test:80/',
      'https://login.mockstore.test:443443/',
      // Userinfo and embedded credentials.
      'https://login.mockstore.test@evil.example/',
      'https://login.mockstore.test:443@evil.example/',
      'https://user:pass@login.mockstore.test/',
      'https://user@login.mockstore.test/',
      'https://:@login.mockstore.test/',
      'https://evil.example@login.mockstore.test/',
      'https://login.mockstore.test%40evil.example/',
      'https://login.mockstore.test%2F@evil.example/',
      // Suffix and prefix tricks.
      'https://login.mockstore.test.evil.example/',
      'https://evil.example/login.mockstore.test',
      'https://evillogin.mockstore.test/',
      'https://xn--login.mockstore.test/',
      // Hosts the network wildcard covers but sign-in does not.
      'https://other.mockstore.test/',
      'https://mockstore.test/',
      'https://a.login.mockstore.test/',
      // Backslashes, whitespace and control characters.
      r'https://login.mockstore.test\@evil.example/',
      r'https://login.mockstore.test\.evil.example/',
      r'https://evil.example\login.mockstore.test/',
      r'https:\\login.mockstore.test/',
      ' https://login.mockstore.test/',
      'https://login.mockstore.test/ ',
      'https://login.mockstore.test/\n',
      'https://login.mock\tstore.test/',
      'https://login.mockstore.test\u0000.evil.example/',
      // Trailing dots beyond one, and empty labels.
      'https://login.mockstore.test../',
      'https://login..mockstore.test/',
      // IDN look-alikes and unmapped spellings.
      'https://lоgin.mockstore.test/',
      'https://ｌｏｇｉｎ.mockstore.test/',
      'https://login。mockstore.test/',
      'https://auth.bucher.example/',
      'https://AUTH.BÜCHER.example/',
      // IP literals.
      'https://127.0.0.1/',
      'https://[::1]/',
      'https://2130706433/',
    ];

    for (final url in allowed) {
      test('allows ${Uri.encodeFull(url)}', () {
        expect(domains.allowsUrl(url), isTrue);
        final checked = domains.checkedUri(Uri.parse(url))!;
        expect(domains.hosts, contains(checked.host));
      });
    }
    for (final url in refused) {
      test('refuses ${Uri.encodeComponent(url)}', () {
        expect(domains.allowsUrl(url), isFalse);
        final uri = Uri.tryParse(url);
        if (uri != null && !url.contains(RegExp(r'[\\\s\x00-\x1F]'))) {
          expect(domains.allowsUri(uri), isFalse);
          expect(domains.checkedUri(uri), isNull);
        }
      });
    }

    test('checkedUri carries the canonical host to load', () {
      expect(
        domains.checkedUri(Uri.parse('https://LOGIN.mockstore.test./a?b#c')),
        Uri.parse('https://login.mockstore.test/a?b#c'),
      );
    });

    test('allowsHost is exact after normalisation', () {
      expect(domains.allowsHost('login.mockstore.test'), isTrue);
      expect(domains.allowsHost('Login.MockStore.test.'), isTrue);
      expect(domains.allowsHost('auth.bücher.example'), isTrue);
      expect(domains.allowsHost('other.mockstore.test'), isFalse);
      expect(domains.allowsHost('mockstore.test'), isFalse);
      expect(domains.allowsHost('.mockstore.test'), isFalse);
      expect(domains.allowsHost('login.mockstore.test..'), isFalse);
      expect(domains.allowsHost(''), isFalse);
    });
  });
}
