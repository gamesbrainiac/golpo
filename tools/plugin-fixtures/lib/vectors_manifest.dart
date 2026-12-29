/// Source of truth of `vectors/manifest.json` (task PLG-120): manifest rule
/// cases and API compatibility cases. Plain data; see `vectors/README.md`.
library;

import 'dart:convert';

import 'vectors_support.dart';

const _missing = 'manifest.missing-field';
const _invalid = 'manifest.invalid-field';
const _unknownCap = 'manifest.unknown-capability';
const _permission = 'manifest.invalid-permission';
const _inconsistent = 'manifest.inconsistent-permissions';
const _setting = 'manifest.invalid-setting';
const _malformed = 'manifest.malformed';
const _encoding = 'manifest.invalid-encoding';
const _duplicate = 'manifest.duplicate-key';
const _tooLarge = 'package.too-large';

/// The host API version the vectors assume.
const hostApiVersion = '1.4';

/// The limits the vectors assume (the Dart host's constants; a test asserts
/// the equality).
const manifestLimits = <String, int>{
  'manifestMaxBytes': 256 * 1024,
  'manifestMaxDepth': 32,
  'idMinLength': 3,
  'idMaxLength': 100,
  'nameMaxLength': 40,
  'descriptionMaxLength': 300,
  'authorNameMaxLength': 100,
  'settingLabelMaxLength': 40,
  'settingKeyMaxLength': 40,
  'maxSettings': 30,
  'maxOptions': 50,
  'optionValueMaxLength': 100,
  'stringDefaultMaxLength': 500,
  'maxNetworkPatterns': 64,
  'maxSignInDomains': 64,
  'maxSafeInteger': 9007199254740991,
};

Map<String, Object?> _base() =>
    deepCopy({
          'id': 'org.example.catalog',
          'name': 'Example Catalog',
          'version': '1.2.0',
          'author': {'name': 'Example Author', 'url': 'https://example.org'},
          'description': 'Searches the example catalogue.',
          'apiVersion': '1.0',
          'capabilities': ['search'],
          'permissions': {
            'network': ['catalog.example.org'],
            'secureStorage': false,
          },
          'bundle': {'file': 'plugin.js', 'sha256': dummySha256},
        })!
        as Map<String, Object?>;

/// A readable file-name-like fragment of [value], for case names.
String _slug(String value) =>
    value.isEmpty ? 'empty' : value.replaceAll(RegExp(r'[^A-Za-z0-9.-]'), '_');

typedef _Edit = void Function(Map<String, Object?> m, Map<String, Object?> p);

/// The base manifest after [edit].
Map<String, Object?> _m([_Edit? edit]) {
  final m = _base();
  edit?.call(m, m['permissions']! as Map<String, Object?>);
  return m;
}

/// An account plugin: capability, secure storage, network and sign-in hosts.
Map<String, Object?> _account({
  List<String> network = const ['*.mockstore.test'],
  Object? signIn = const ['login.mockstore.test'],
  bool secureStorage = true,
  List<String> capabilities = const ['account'],
}) => _m((m, p) {
  m['capabilities'] = capabilities;
  p['network'] = network;
  p['secureStorage'] = secureStorage;
  p['signIn'] = signIn;
});

Map<String, Object?> _withSettings(List<Object?> settings) =>
    _m((m, p) => m['settings'] = settings);

Map<String, Object?> _str(String key, [Object? d = 'x']) => {
  'key': key,
  'label': 'Label',
  'type': 'string',
  'default': d,
};

String _text(Map<String, Object?> manifest) => jsonEncode(manifest);

class _Builder {
  final cases = <Map<String, Object?>>[];

  void _add(
    String name,
    String description,
    Object? input,
    Map<String, Object?> expected,
  ) {
    cases.add({
      'name': name,
      'description': description,
      if (input is Content) ...{
        'inputEncoding': 'bytes',
        'input': input.toJson(),
      } else ...{
        'inputEncoding': 'json',
        'input': input,
      },
      'expected': expected,
    });
  }

  /// A manifest that must be accepted; [network] and [signIn] pin the
  /// canonical hosts the host records.
  void ok(
    String name,
    String description,
    Object? input, {
    List<String>? network,
    List<String>? signIn,
  }) => _add(name, description, input, {
    'ok': true,
    if (network != null || signIn != null)
      'normalized': {'network': ?network, 'signIn': ?signIn},
  });

  /// A manifest that must be rejected with the single error [code] at
  /// [field] (null: no field).
  void bad(
    String name,
    String description,
    Object? input,
    String code,
    String? field,
  ) => _add(name, description, input, rejected([(code, field)]));

  /// A rejection with several errors, all reported in one pass.
  void bad2(String name, String description, Object? input, List<Err> errors) =>
      _add(name, description, input, rejected(errors));
}

/// Raw bytes of [text] with the first [marker] replaced by [bytes].
Content _splice(String text, String marker, List<int> bytes) {
  final at = text.indexOf(marker);
  assert(at >= 0, 'marker $marker not found');
  return Content.bytes([
    ...utf8.encode(text.substring(0, at)),
    ...bytes,
    ...utf8.encode(text.substring(at + marker.length)),
  ]);
}

Object? _nested(int depth) {
  Object? v = 1;
  for (var i = 0; i < depth; i++) {
    v = [v];
  }
  return v;
}

Map<String, Object?> _secret(String key, [Object? d = '']) => {
  'key': key,
  'label': 'Label',
  'type': 'secret',
  'default': d,
};

/// A manifest declaring API [api] with [settings].
Map<String, Object?> _api(String api, List<Object?> settings) => _m((m, p) {
  m['apiVersion'] = api;
  m['settings'] = settings;
});

/// The whole `manifest.json` vector file.
Map<String, Object?> manifestVectors() {
  final b = _Builder();
  _accepted(b);
  _identity(b);
  _capabilities(b);
  _permissions(b);
  _network(b);
  _signIn(b);
  _settings(b);
  _secretSettings(b);
  _anyHost(b);
  _fileRefs(b);
  _unknownFields(b);
  _strictReader(b);
  return {
    'format': vectorFormat,
    'note':
        'Generated by tools/plugin-fixtures (make plugin-fixtures); do not '
        'edit by hand. Schema: vectors/README.md.',
    'hostApiVersion': hostApiVersion,
    'limits': manifestLimits,
    'cases': b.cases,
    'apiCompatibility': _apiCompatibility(),
  };
}

/// The network permission `*` (plugin API 1.3, allow-any-host).
void _anyHost(_Builder b) {
  Map<String, Object?> manifest(
    String api,
    List<String> network, {
    List<String>? signIn,
  }) => _m((m, p) {
    m['apiVersion'] = api;
    p['network'] = network;
    if (signIn != null) {
      m['capabilities'] = ['search', 'account'];
      p['signIn'] = signIn;
      p['secureStorage'] = true;
    }
  });
  b.ok(
    'any-host-api-1-3',
    '* alone on API 1.3 (spec: Any website accepted on API 1.3).',
    manifest('1.3', ['*']),
    network: ['*'],
  );
  b.ok(
    'any-host-beside-named-api-1-3',
    '* beside named hosts on API 1.3.',
    manifest('1.3', ['*', 'api.example.org']),
    network: ['*', 'api.example.org'],
  );
  b.ok(
    'any-host-covers-sign-in-host',
    'A sign-in domain is an exact host that * covers.',
    manifest('1.3', ['*'], signIn: ['login.example.org']),
    network: ['*'],
    signIn: ['login.example.org'],
  );
  for (final v in ['1.0', '1.1', '1.2']) {
    b.bad(
      'any-host-api-${v.replaceAll('.', '-')}',
      '* on API $v (spec: Any website refused below API 1.3).',
      manifest(v, ['api.example.org', '*']),
      _permission,
      'permissions.network[1]',
    );
  }
  b.bad(
    'any-host-as-sign-in-domain',
    '* is never a sign-in domain (spec: Any website is not a sign-in domain).',
    manifest('1.3', ['*'], signIn: ['*']),
    _permission,
    'permissions.signIn[0]',
  );
  b.bad(
    'any-host-does-not-cover-a-local-sign-in-host',
    'A sign-in host under test must be named.',
    manifest('1.3', ['*'], signIn: ['login.mockstore.test']),
    _permission,
    'permissions.signIn[0]',
  );
}

/// The `secret` setting type (plugin API 1.1, add-librivox-debrid).
void _secretSettings(_Builder b) {
  b.ok(
    'secret-setting-valid-api-1-1',
    'A secret setting with the empty default on API 1.1 (spec: Secret setting accepted on API 1.1).',
    _api('1.1', [_secret('torboxApiKey')]),
  );
  b.ok(
    'secret-setting-valid-with-other-types',
    'A secret next to an enum and a string setting on API 1.1.',
    _api('1.1', [
      {
        'key': 'route',
        'label': 'Route',
        'type': 'enum',
        'default': 'direct',
        'options': [
          {'value': 'direct', 'label': 'Direct'},
          {'value': 'torbox', 'label': 'TorBox'},
        ],
      },
      _str('name'),
      _secret('torboxApiKey'),
    ]),
  );
  b.ok(
    'secret-setting-valid-api-1-2',
    'A secret setting on a later minor is accepted.',
    _api('1.2', [_secret('apiKey')]),
  );
  b.bad(
    'secret-setting-default-not-empty',
    'A secret with a default value (spec: Secret setting with a default value rejected).',
    _api('1.1', [_secret('apiKey', 'TEST-KEY')]),
    _setting,
    'settings[0].default',
  );
  b.bad(
    'secret-setting-default-space',
    'A secret whose default is a single space is not empty.',
    _api('1.1', [_secret('apiKey', ' ')]),
    _setting,
    'settings[0].default',
  );
  b.bad(
    'secret-setting-default-wrong-type',
    'A secret with a numeric default.',
    _api('1.1', [_secret('apiKey', 5)]),
    _setting,
    'settings[0].default',
  );
  b.bad(
    'secret-setting-default-missing',
    'A secret without a default.',
    _api('1.1', [
      {'key': 'apiKey', 'label': 'Label', 'type': 'secret'},
    ]),
    _missing,
    'settings[0].default',
  );
  b.bad(
    'secret-setting-api-1-0',
    'A secret on API 1.0 (spec: Secret setting rejected on API 1.0).',
    _api('1.0', [_secret('apiKey')]),
    _setting,
    'settings[0].type',
  );
  b.bad2(
    'secret-setting-api-1-0-and-default',
    'A secret on API 1.0 with a default reports both errors.',
    _api('1.0', [_secret('apiKey', 'TEST-KEY')]),
    [(_setting, 'settings[0].default'), (_setting, 'settings[0].type')],
  );
  b.bad(
    'secret-setting-second-entry-api-1-0',
    'Only the secret entry is named when the API is 1.0.',
    _api('1.0', [_str('name'), _secret('apiKey')]),
    _setting,
    'settings[1].type',
  );
  b.bad(
    'secret-setting-type-wrong-case',
    'Setting types are case sensitive: Secret is unknown.',
    _api('1.1', [
      {'key': 'apiKey', 'label': 'Label', 'type': 'Secret', 'default': ''},
    ]),
    _setting,
    'settings[0].type',
  );
  b.bad(
    'secret-setting-password-still-refused',
    'A password setting stays refused on API 1.1.',
    _api('1.1', [
      {'key': 'pw', 'label': 'Password', 'type': 'password', 'default': ''},
    ]),
    _setting,
    'settings[0].type',
  );
}

void _accepted(_Builder b) {
  b.ok('minimal-valid', 'The smallest useful manifest.', _m());
  b.ok(
    'valid-every-capability',
    'All six capabilities with secure storage and sign-in domains.',
    _account(
      capabilities: [
        'search',
        'source',
        'account',
        'metadata',
        'progress-sync',
        'texts',
      ],
    ),
    network: ['*.mockstore.test'],
    signIn: ['login.mockstore.test'],
  );
  b.ok(
    'valid-optional-fields',
    'Author URL, a setting of every type, an icon and a keyId.',
    _m((m, p) {
      m['icon'] = {'file': 'icon.png', 'sha256': dummySha256};
      m['keyId'] = 'ed25519:AAAA';
      m['settings'] = [
        _str('region'),
        {'key': 'flag', 'label': 'Flag', 'type': 'boolean', 'default': true},
        {'key': 'count', 'label': 'Count', 'type': 'integer', 'default': 3},
        {
          'key': 'mode',
          'label': 'Mode',
          'type': 'enum',
          'options': [
            {'value': 'a', 'label': 'A'},
            {'value': 'b', 'label': 'B'},
          ],
          'default': 'a',
        },
      ];
    }),
  );
  b.ok(
    'null-optional-members-are-absent',
    'null for author.url, icon, settings and permissions.signIn counts as '
        'absent.',
    _m((m, p) {
      (m['author']! as Map<String, Object?>)['url'] = null;
      m['icon'] = null;
      m['settings'] = null;
      p['signIn'] = null;
    }),
  );
  b.ok(
    'texts-alone',
    'The texts capability on its own (spec: Texts alone is allowed).',
    _m((m, p) => m['capabilities'] = ['texts']),
  );
  b.ok(
    'metadata-alone',
    'The metadata capability on its own.',
    _m((m, p) => m['capabilities'] = ['metadata']),
  );
  b.ok(
    'progress-sync-alone',
    'The progress-sync capability on its own.',
    _m((m, p) => m['capabilities'] = ['progress-sync']),
  );
  b.ok(
    'no-network-access',
    'An empty network list means no network access and is valid.',
    _m((m, p) => p['network'] = <String>[]),
    network: [],
  );
  b.ok(
    'secure-storage-without-account',
    'secureStorage true without the account capability is allowed.',
    _m((m, p) => p['secureStorage'] = true),
  );
}

void _identity(_Builder b) {
  b.ok(
    'id-minimum-length',
    'An id of exactly 3 characters (a.b).',
    _m((m, p) => m['id'] = 'a.b'),
  );
  b.bad(
    'id-two-characters',
    'An id of 2 characters is below the minimum.',
    _m((m, p) => m['id'] = 'ab'),
    _invalid,
    'id',
  );
  b.ok(
    'id-maximum-length',
    'An id of exactly 100 characters.',
    _m((m, p) => m['id'] = 'org.example.${'a' * 88}'),
  );
  b.bad(
    'id-over-maximum-length',
    'An id of 101 characters.',
    _m((m, p) => m['id'] = 'org.example.${'a' * 89}'),
    _invalid,
    'id',
  );
  b.ok(
    'id-hyphen-and-digit-segments',
    'Hyphens inside segments and digits in later segments are allowed.',
    _m((m, p) => m['id'] = 'org.ex-ample.1p-2'),
  );
  b.ok(
    'id-setting-as-non-last-part',
    'The word setting is allowed in any part but the last: org.setting.example.',
    _m((m, p) => m['id'] = 'org.setting.example'),
  );
  b.ok(
    'id-settings-last-part',
    'settings (plural) as the last part is allowed: org.example.settings.',
    _m((m, p) => m['id'] = 'org.example.settings'),
  );
  b.ok(
    'id-ends-with-setting-without-dot',
    'A last part that merely ends in setting is allowed: org.example.mysetting.',
    _m((m, p) => m['id'] = 'org.example.mysetting'),
  );
  b.bad(
    'id-last-part-setting',
    'A last part of setting is refused: its keychain names would overlap '
        'the secret settings of org.example.',
    _m((m, p) => m['id'] = 'org.example.setting'),
    _invalid,
    'id',
  );
  for (final (name, id, why) in const [
    ('id-spaces-and-capitals', 'LibriVox Catalog', 'the spec example'),
    ('id-uppercase', 'Org.example.plugin', 'uppercase letters'),
    ('id-no-dot', 'catalog', 'not reverse-DNS: no dot'),
    ('id-leading-dot', '.org.example', 'a leading dot'),
    ('id-trailing-dot', 'org.example.', 'a trailing dot'),
    ('id-empty-segment', 'org..example', 'an empty segment'),
    ('id-leading-hyphen-segment', 'org.-example', 'a segment starting with -'),
    ('id-trailing-hyphen-segment', 'org.example-', 'a segment ending with -'),
    ('id-double-hyphen-segment', 'org.ex--ample', 'two hyphens in a row'),
    ('id-underscore', 'org.example_x', 'an underscore'),
    ('id-leading-digit', '1org.example', 'the first segment starting with 0-9'),
    ('id-non-ascii', 'org.exämple', 'a non-ASCII letter'),
    ('id-empty', '', 'an empty string'),
  ]) {
    b.bad(
      name,
      'Invalid id: $why.',
      _m((m, p) => m['id'] = id),
      _invalid,
      'id',
    );
  }
  b.bad(
    'id-not-a-string',
    'id must be a string.',
    _m((m, p) => m['id'] = 7),
    _invalid,
    'id',
  );
  b.bad(
    'id-missing',
    'id is required.',
    _m((m, p) => m.remove('id')),
    _missing,
    'id',
  );
  b.bad(
    'id-null',
    'A null id counts as missing.',
    _m((m, p) => m['id'] = null),
    _missing,
    'id',
  );

  b.ok(
    'name-single-character',
    'A name of one character.',
    _m((m, p) => m['name'] = 'A'),
  );
  b.ok(
    'name-maximum-length',
    'A name of exactly 40 characters.',
    _m((m, p) => m['name'] = 'n' * 40),
  );
  b.bad(
    'name-over-maximum-length',
    'A name of 41 characters.',
    _m((m, p) => m['name'] = 'n' * 41),
    _invalid,
    'name',
  );
  b.ok(
    'name-counts-code-points',
    '40 emoji are 40 characters (80 UTF-16 units); lengths count Unicode '
        'code points.',
    _m((m, p) => m['name'] = '\u{1F600}' * 40),
  );
  b.bad(
    'name-over-maximum-code-points',
    '41 emoji are 41 characters.',
    _m((m, p) => m['name'] = '\u{1F600}' * 41),
    _invalid,
    'name',
  );
  b.bad(
    'name-empty',
    'An empty name.',
    _m((m, p) => m['name'] = ''),
    _invalid,
    'name',
  );
  b.bad(
    'name-whitespace-only',
    'A name of only spaces.',
    _m((m, p) => m['name'] = '   '),
    _invalid,
    'name',
  );
  b.bad(
    'name-control-character',
    'A tab inside the name.',
    _m((m, p) => m['name'] = 'Tab\there'),
    _invalid,
    'name',
  );
  b.bad(
    'name-c1-control-character',
    'U+0085 (a C1 control) inside the name.',
    _m((m, p) => m['name'] = 'Next\u0085Line'),
    _invalid,
    'name',
  );
  b.bad(
    'name-missing',
    'name is required.',
    _m((m, p) => m.remove('name')),
    _missing,
    'name',
  );
  b.bad(
    'name-not-a-string',
    'name must be a string.',
    _m((m, p) => m['name'] = ['x']),
    _invalid,
    'name',
  );

  b.ok(
    'description-empty',
    'An empty description is allowed.',
    _m((m, p) => m['description'] = ''),
  );
  b.ok(
    'description-maximum-length',
    'A description of exactly 300 characters.',
    _m((m, p) => m['description'] = 'd' * 300),
  );
  b.bad(
    'description-over-maximum-length',
    'A description of 301 characters.',
    _m((m, p) => m['description'] = 'd' * 301),
    _invalid,
    'description',
  );
  b.ok(
    'description-with-newlines',
    'Line feeds and carriage returns are allowed in the description.',
    _m((m, p) => m['description'] = 'one\ntwo\r\nthree'),
  );
  b.bad(
    'description-tab',
    'A tab is a control character even in the description.',
    _m((m, p) => m['description'] = 'tab\there'),
    _invalid,
    'description',
  );
  b.bad(
    'description-nul',
    'A NUL character in the description.',
    _m((m, p) => m['description'] = 'a\u0000b'),
    _invalid,
    'description',
  );
  b.bad(
    'description-delete-character',
    'U+007F in the description.',
    _m((m, p) => m['description'] = 'a\u007Fb'),
    _invalid,
    'description',
  );
  b.bad(
    'description-missing',
    'description is required.',
    _m((m, p) => m.remove('description')),
    _missing,
    'description',
  );
  b.bad(
    'description-not-a-string',
    'description must be a string.',
    _m((m, p) => m['description'] = 5),
    _invalid,
    'description',
  );

  b.bad(
    'author-missing',
    'author is required.',
    _m((m, p) => m.remove('author')),
    _missing,
    'author',
  );
  b.bad(
    'author-not-an-object',
    'author must be an object.',
    _m((m, p) => m['author'] = 'Someone'),
    _invalid,
    'author',
  );
  b.bad(
    'author-name-missing',
    'author.name is required.',
    _m((m, p) => m['author'] = {'url': 'https://example.org'}),
    _missing,
    'author.name',
  );
  b.bad(
    'author-name-empty',
    'An empty author name.',
    _m((m, p) => m['author'] = {'name': ''}),
    _invalid,
    'author.name',
  );
  b.ok(
    'author-name-maximum-length',
    'An author name of exactly 100 characters.',
    _m((m, p) => m['author'] = {'name': 'a' * 100}),
  );
  b.bad(
    'author-name-over-maximum-length',
    'An author name of 101 characters.',
    _m((m, p) => m['author'] = {'name': 'a' * 101}),
    _invalid,
    'author.name',
  );
  b.bad(
    'author-name-control-character',
    'A newline in the author name.',
    _m((m, p) => m['author'] = {'name': 'a\nb'}),
    _invalid,
    'author.name',
  );
  b.bad(
    'author-url-not-a-string',
    'author.url, when present, must be a string.',
    _m((m, p) => m['author'] = {'name': 'A', 'url': 5}),
    _invalid,
    'author.url',
  );
  b.ok(
    'author-without-url',
    'author.url is optional.',
    _m((m, p) => m['author'] = {'name': 'A'}),
  );

  for (final v in const [
    '0.0.0',
    '1.2.0',
    '10.20.30',
    '1.0.0-alpha',
    '1.0.0-alpha.1',
    '1.0.0-0.3.7',
    '1.0.0-x-y-z.--',
    '1.0.0+build.5',
    '1.2.0-beta.1+build.5',
    '1.0.0-0a',
  ]) {
    b.ok(
      'version-$v',
      'Valid semantic version $v.',
      _m((m, p) => m['version'] = v),
    );
  }
  var versionIndex = 0;
  for (final v in const [
    '1.2',
    '1',
    '01.2.0',
    '1.02.0',
    '1.2.03',
    'v1.2.0',
    '1.2.0.4',
    '1.2.0-',
    '1.2.0+',
    '1.2.0-01',
    '1.2.0-a..b',
    '1.2.0-a_b',
    '1.2.0-beta+',
    ' 1.2.0',
    '1.2.0 ',
    '1.2.0\n',
    '1.2.-1',
    '',
  ]) {
    b.bad(
      'version-invalid-${versionIndex++}-${_slug(v)}',
      'Not a semantic version: ${jsonEncode(v)}.',
      _m((m, p) => m['version'] = v),
      _invalid,
      'version',
    );
  }
  b.bad(
    'version-missing',
    'version is required (spec: Missing version).',
    _m((m, p) => m.remove('version')),
    _missing,
    'version',
  );
  b.bad(
    'version-not-a-string',
    'version must be a string.',
    _m((m, p) => m['version'] = 1.2),
    _invalid,
    'version',
  );

  for (final v in const ['1.0', '0.0', '0.9', '1.10', '12.345', '2.0']) {
    b.ok(
      'api-version-$v',
      'Well-formed apiVersion $v (compatibility is a separate check).',
      _m((m, p) => m['apiVersion'] = v),
    );
  }
  var apiIndex = 0;
  for (final v in const [
    '1',
    '1.',
    '.1',
    '1.0.0',
    '01.0',
    '1.00',
    '1.x',
    'v1.0',
    '1.0-beta',
    ' 1.0',
    '',
    '-1.0',
  ]) {
    b.bad(
      'api-version-invalid-${apiIndex++}-${_slug(v)}',
      'Not major.minor: ${jsonEncode(v)}.',
      _m((m, p) => m['apiVersion'] = v),
      _invalid,
      'apiVersion',
    );
  }
  b.bad(
    'api-version-missing',
    'apiVersion is required.',
    _m((m, p) => m.remove('apiVersion')),
    _missing,
    'apiVersion',
  );
  b.bad(
    'api-version-number',
    'apiVersion must be a string, not the number 1.0.',
    _m((m, p) => m['apiVersion'] = 1.0),
    _invalid,
    'apiVersion',
  );

  b.bad2(
    'multiple-errors-in-one-pass',
    'An invalid id and a missing version are both reported (spec: Multiple '
        'field errors reported together).',
    _m((m, p) {
      m['id'] = 'LibriVox Catalog';
      m.remove('version');
    }),
    [(_missing, 'version'), (_invalid, 'id')],
  );
  b.bad2(
    'multiple-identity-errors',
    'Every identity rule violation is reported.',
    _m((m, p) {
      m['name'] = '';
      m['description'] = 'd' * 301;
      m['author'] = {'name': ''};
    }),
    [(_invalid, 'name'), (_invalid, 'description'), (_invalid, 'author.name')],
  );
  b.bad2(
    'structure-errors-stop-semantic-rules',
    'A missing bundle is a structural error: the permission rules do not run, '
        'so the invalid network entry is not reported.',
    _m((m, p) {
      m.remove('bundle');
      p['network'] = ['*.com'];
    }),
    [(_missing, 'bundle')],
  );
}

void _capabilities(_Builder b) {
  b.ok(
    'capabilities-search-source-account',
    'Known capabilities are accepted (spec: Known capabilities accepted).',
    _account(capabilities: ['search', 'source', 'account']),
  );
  b.bad(
    'capability-unknown',
    'filesystem is not a capability.',
    _m((m, p) => m['capabilities'] = ['filesystem']),
    _unknownCap,
    'capabilities[0]',
  );
  b.bad(
    'capability-unknown-after-known',
    'The error names the index of the unknown entry.',
    _m((m, p) => m['capabilities'] = ['search', 'filesystem']),
    _unknownCap,
    'capabilities[1]',
  );
  b.bad(
    'capability-wrong-case',
    'Capability names are case sensitive.',
    _m((m, p) => m['capabilities'] = ['Search']),
    _unknownCap,
    'capabilities[0]',
  );
  b.bad(
    'capability-progress-underscore',
    'The name is progress-sync, not progress_sync.',
    _m((m, p) => m['capabilities'] = ['progress_sync']),
    _unknownCap,
    'capabilities[0]',
  );
  b.bad(
    'capabilities-empty',
    'An empty list (spec: Empty capability list rejected).',
    _m((m, p) => m['capabilities'] = <String>[]),
    _missing,
    'capabilities',
  );
  b.bad(
    'capabilities-missing',
    'capabilities is required.',
    _m((m, p) => m.remove('capabilities')),
    _missing,
    'capabilities',
  );
  b.bad(
    'capabilities-not-an-array',
    'capabilities must be an array.',
    _m((m, p) => m['capabilities'] = 'search'),
    _invalid,
    'capabilities',
  );
  b.bad(
    'capability-not-a-string',
    'A capability entry must be a string.',
    _m((m, p) => m['capabilities'] = [1]),
    _invalid,
    'capabilities[0]',
  );
  b.bad(
    'capability-duplicate',
    'A capability declared twice; the second is reported.',
    _m((m, p) => m['capabilities'] = ['search', 'metadata', 'search']),
    _invalid,
    'capabilities[2]',
  );
}

void _permissions(_Builder b) {
  b.bad(
    'permissions-missing',
    'permissions is required.',
    _m((m, p) => m.remove('permissions')),
    _missing,
    'permissions',
  );
  b.bad(
    'permissions-not-an-object',
    'permissions must be an object.',
    _m((m, p) => m['permissions'] = []),
    _invalid,
    'permissions',
  );
  b.bad(
    'permissions-network-missing',
    'permissions.network is required (an empty list means no access).',
    _m((m, p) => p.remove('network')),
    _missing,
    'permissions.network',
  );
  b.bad(
    'permissions-network-not-an-array',
    'permissions.network must be an array.',
    _m((m, p) => p['network'] = 'example.org'),
    _invalid,
    'permissions.network',
  );
  b.bad(
    'permissions-network-entry-not-a-string',
    'A network entry must be a string.',
    _m((m, p) => p['network'] = ['example.org', 5]),
    _invalid,
    'permissions.network[1]',
  );
  b.bad(
    'permissions-secure-storage-missing',
    'permissions.secureStorage is required.',
    _m((m, p) => p.remove('secureStorage')),
    _missing,
    'permissions.secureStorage',
  );
  b.bad(
    'permissions-secure-storage-string',
    'secureStorage must be a boolean, not the string "true".',
    _m((m, p) => p['secureStorage'] = 'true'),
    _invalid,
    'permissions.secureStorage',
  );
  b.bad(
    'permissions-secure-storage-number',
    'secureStorage must be a boolean, not 1.',
    _m((m, p) => p['secureStorage'] = 1),
    _invalid,
    'permissions.secureStorage',
  );
  b.bad(
    'account-without-secure-storage',
    'account with secureStorage false (spec: Account plugin without secure '
        'storage is rejected).',
    _account(secureStorage: false),
    _inconsistent,
    'permissions.secureStorage',
  );
}

void _network(_Builder b) {
  b.ok(
    'network-exact-and-wildcard',
    'Exact and wildcard entries (spec: Exact and wildcard domains accepted).',
    _m((m, p) => p['network'] = ['librivox.org', '*.archive.org']),
    network: ['librivox.org', '*.archive.org'],
  );
  b.ok(
    'network-normalised',
    'Entries are lowercased, lose one trailing dot and get A-labels; the '
        'canonical forms are recorded.',
    _m(
      (m, p) =>
          p['network'] = ['LibriVox.ORG', '*.Archive.Org.', 'Bücher.Example.'],
    ),
    network: ['librivox.org', '*.archive.org', 'xn--bcher-kva.example'],
  );
  b.ok(
    'network-private-suffix-host',
    'A host under a PRIVATE public suffix (github.io) is a valid exact host.',
    _m((m, p) => p['network'] = ['user.github.io']),
    network: ['user.github.io'],
  );
  b.ok(
    'network-wildcard-under-private-suffix-host',
    'A wildcard below a registrable name under a private suffix is valid.',
    _m((m, p) => p['network'] = ['*.user.github.io']),
    network: ['*.user.github.io'],
  );
  b.ok(
    'network-maximum-entries',
    'Exactly 64 network entries.',
    _m(
      (m, p) => p['network'] = [for (var i = 0; i < 64; i++) 'h$i.example.org'],
    ),
  );
  b.bad(
    'network-too-many-entries',
    '65 network entries; the error names the list, not an entry.',
    _m(
      (m, p) => p['network'] = [for (var i = 0; i < 65; i++) 'h$i.example.org'],
    ),
    _permission,
    'permissions.network',
  );
  for (final (name, entry) in const [
    ('wildcard-public-suffix', '*.com'),
    ('wildcard-bare-star', '*'),
    ('wildcard-multi-level-suffix', '*.co.uk'),
    ('ipv4-literal', '192.168.1.10'),
    ('ipv6-literal', '[::1]'),
    ('localhost', 'localhost'),
    ('scheme', 'https://librivox.org'),
    ('port', 'librivox.org:8080'),
    ('path', 'librivox.org/api'),
    ('single-label', 'intranet'),
    ('public-suffix', 'co.uk'),
    ('empty', ''),
    ('whitespace', 'libri vox.org'),
    ('wildcard-in-the-middle', 'a.*.example.org'),
    ('percent-escape', 'libri%76ox.org'),
  ]) {
    b.bad(
      'network-invalid-$name',
      'Network entry ${jsonEncode(entry)} is rejected.',
      _m((m, p) => p['network'] = ['ok.example.org', entry]),
      _permission,
      'permissions.network[1]',
    );
  }
  b.bad(
    'network-duplicate-after-normalisation',
    'Entries equal after normalisation are duplicates; the later one is '
        'reported.',
    _m((m, p) => p['network'] = ['example.org', 'EXAMPLE.org.']),
    _permission,
    'permissions.network[1]',
  );
  b.ok(
    'network-wildcard-and-its-apex-are-distinct',
    'The apex and the wildcard of a domain are separate entries.',
    _m((m, p) => p['network'] = ['archive.org', '*.archive.org']),
    network: ['archive.org', '*.archive.org'],
  );
  b.bad2(
    'network-every-bad-entry-is-reported',
    'Every bad entry is reported in one pass.',
    _m((m, p) => p['network'] = ['*.com', 'good.example.org', '10.0.0.1']),
    [
      (_permission, 'permissions.network[0]'),
      (_permission, 'permissions.network[2]'),
    ],
  );
}

void _signIn(_Builder b) {
  b.ok(
    'sign-in-valid',
    'account, network *.mockstore.test and sign-in login.mockstore.test '
        '(spec: Account plugin with sign-in domains).',
    _account(),
    network: ['*.mockstore.test'],
    signIn: ['login.mockstore.test'],
  );
  b.ok(
    'sign-in-exact-network-match',
    'A sign-in host covered by an exact network entry.',
    _account(
      network: ['accounts.example.com'],
      signIn: ['accounts.example.com'],
    ),
    signIn: ['accounts.example.com'],
  );
  b.ok(
    'sign-in-normalised',
    'Sign-in hosts are normalised like network entries; the canonical hosts '
        'are recorded.',
    _account(
      network: ['*.example.com', 'xn--bcher-kva.example'],
      signIn: ['Login.Example.COM.', 'Bücher.Example'],
    ),
    network: ['*.example.com', 'xn--bcher-kva.example'],
    signIn: ['login.example.com', 'xn--bcher-kva.example'],
  );
  b.bad(
    'sign-in-missing-with-account',
    'account without permissions.signIn (spec: Account plugin without '
        'sign-in domains).',
    _m((m, p) {
      m['capabilities'] = ['account'];
      p['secureStorage'] = true;
    }),
    _inconsistent,
    'permissions.signIn',
  );
  b.bad(
    'sign-in-null-with-account',
    'A null signIn counts as absent.',
    _account(signIn: null),
    _inconsistent,
    'permissions.signIn',
  );
  b.bad(
    'sign-in-empty-with-account',
    'An empty signIn list with account.',
    _account(signIn: <String>[]),
    _inconsistent,
    'permissions.signIn',
  );
  b.bad(
    'sign-in-without-account',
    'signIn declared without account (spec: Sign-in domains without '
        'account).',
    _m((m, p) {
      p['network'] = ['login.example.com'];
      p['signIn'] = ['login.example.com'];
    }),
    _inconsistent,
    'permissions.signIn',
  );
  b.bad(
    'sign-in-empty-without-account',
    'Even an empty signIn list is forbidden without account.',
    _m((m, p) => p['signIn'] = <String>[]),
    _inconsistent,
    'permissions.signIn',
  );
  b.bad(
    'sign-in-not-an-array',
    'signIn must be an array.',
    _account(signIn: 'login.mockstore.test'),
    _invalid,
    'permissions.signIn',
  );
  b.bad(
    'sign-in-entry-not-a-string',
    'A signIn entry must be a string.',
    _account(signIn: ['login.mockstore.test', 3]),
    _invalid,
    'permissions.signIn[1]',
  );
  b.bad(
    'sign-in-outside-network',
    'A sign-in host no network entry matches (spec: Sign-in domain outside '
        'the network permissions).',
    _account(
      network: ['catalog.example.org'],
      signIn: ['accounts.example.com'],
    ),
    _permission,
    'permissions.signIn[0]',
  );
  b.bad(
    'sign-in-apex-of-network-wildcard',
    'A wildcard network entry does not cover its apex.',
    _account(network: ['*.example.com'], signIn: ['example.com']),
    _permission,
    'permissions.signIn[0]',
  );
  b.bad(
    'sign-in-two-levels-below-network-wildcard',
    'A wildcard network entry covers one label only.',
    _account(network: ['*.example.com'], signIn: ['a.login.example.com']),
    _permission,
    'permissions.signIn[0]',
  );
  b.bad(
    'sign-in-wildcard-entry',
    'A sign-in entry must be an exact host, never a wildcard.',
    _account(network: ['*.example.com'], signIn: ['*.example.com']),
    _permission,
    'permissions.signIn[0]',
  );
  b.bad(
    'sign-in-duplicate-after-normalisation',
    'Two entries equal after normalisation; the later one is reported.',
    _account(
      network: ['*.example.com'],
      signIn: ['login.example.com', 'LOGIN.example.com.'],
    ),
    _permission,
    'permissions.signIn[1]',
  );
  for (final (name, entry) in const [
    ('ipv4-literal', '192.168.1.10'),
    ('ipv6-literal', '[::1]'),
    ('localhost', 'localhost'),
    ('scheme', 'https://login.example.com'),
    ('port', 'login.example.com:8443'),
    ('path', 'login.example.com/signin'),
    ('userinfo', 'user@login.example.com'),
    ('empty', ''),
    ('single-label', 'login'),
    ('public-suffix', 'co.uk'),
    ('whitespace', 'login .example.com'),
  ]) {
    b.bad(
      'sign-in-invalid-$name',
      'Sign-in entry ${jsonEncode(entry)} is rejected.',
      _account(
        network: ['*.example.com', 'login.example.com'],
        signIn: [entry],
      ),
      _permission,
      'permissions.signIn[0]',
    );
  }
  b.ok(
    'sign-in-maximum-entries',
    'Exactly 64 sign-in hosts, all covered by one network wildcard.',
    _account(
      network: ['*.mockstore.test'],
      signIn: [for (var i = 0; i < 64; i++) 'h$i.mockstore.test'],
    ),
    signIn: [for (var i = 0; i < 64; i++) 'h$i.mockstore.test'],
  );
  b.bad(
    'sign-in-too-many-entries',
    '65 sign-in hosts; the error names the list.',
    _account(
      network: ['*.mockstore.test'],
      signIn: [for (var i = 0; i < 65; i++) 'h$i.mockstore.test'],
    ),
    _permission,
    'permissions.signIn',
  );
  b.bad2(
    'sign-in-every-bad-entry-is-reported',
    'Each bad sign-in entry is reported in one pass.',
    _account(
      network: ['*.example.com'],
      signIn: ['*.example.com', 'login.example.com', 'other.test.org'],
    ),
    [
      (_permission, 'permissions.signIn[0]'),
      (_permission, 'permissions.signIn[2]'),
    ],
  );
  b.bad2(
    'sign-in-invalid-network-entry-matches-nothing',
    'A bad network entry is reported and covers no sign-in host.',
    _account(network: ['*.com'], signIn: ['login.example.com']),
    [
      (_permission, 'permissions.network[0]'),
      (_permission, 'permissions.signIn[0]'),
    ],
  );
}

Map<String, Object?> _enumSetting({
  String key = 'region',
  Object? options,
  Object? def = 'us',
}) => {
  'key': key,
  'label': 'Region',
  'type': 'enum',
  'options':
      options ??
      [
        {'value': 'us', 'label': 'US'},
        {'value': 'uk', 'label': 'UK'},
        {'value': 'de', 'label': 'DE'},
      ],
  'default': def,
};

void _settings(_Builder b) {
  b.ok('settings-absent', 'settings is optional.', _m());
  b.ok('settings-empty', 'An empty settings list.', _withSettings(const []));
  b.ok(
    'settings-enum-valid',
    'An enum setting region with options us, uk, de and default us (spec: '
        'Valid settings schema).',
    _withSettings([_enumSetting()]),
  );
  b.ok(
    'settings-boolean-and-integer-valid',
    'Boolean and integer settings with matching defaults, including '
        'negative and zero.',
    _withSettings([
      {'key': 'a', 'label': 'A', 'type': 'boolean', 'default': false},
      {'key': 'b', 'label': 'B', 'type': 'integer', 'default': 0},
      {'key': 'c', 'label': 'C', 'type': 'integer', 'default': -42},
    ]),
  );
  b.ok(
    'settings-string-default-empty',
    'An empty string default is allowed.',
    _withSettings([_str('s', '')]),
  );
  b.ok(
    'settings-string-default-maximum-length',
    'A string default of exactly 500 characters.',
    _withSettings([_str('s', 'x' * 500)]),
  );
  b.bad(
    'settings-string-default-too-long',
    'A string default of 501 characters.',
    _withSettings([_str('s', 'x' * 501)]),
    _setting,
    'settings[0].default',
  );
  b.ok(
    'settings-string-default-counts-code-points',
    '500 emoji are 500 characters.',
    _withSettings([_str('s', '\u{1F600}' * 500)]),
  );
  b.bad(
    'settings-default-wrong-type-integer',
    'An integer setting with default "ten" (spec: Default does not match '
        'type).',
    _withSettings([
      {'key': 'n', 'label': 'N', 'type': 'integer', 'default': 'ten'},
    ]),
    _setting,
    'settings[0].default',
  );
  b.bad(
    'settings-default-fractional-integer',
    'An integer setting with default 1.5.',
    _withSettings([
      {'key': 'n', 'label': 'N', 'type': 'integer', 'default': 1.5},
    ]),
    _setting,
    'settings[0].default',
  );
  b.bad(
    'settings-default-wrong-type-boolean',
    'A boolean setting with default "true".',
    _withSettings([
      {'key': 'n', 'label': 'N', 'type': 'boolean', 'default': 'true'},
    ]),
    _setting,
    'settings[0].default',
  );
  b.bad(
    'settings-default-wrong-type-string',
    'A string setting with a numeric default.',
    _withSettings([_str('s', 5)]),
    _setting,
    'settings[0].default',
  );
  b.bad(
    'settings-default-missing',
    'A setting without default.',
    _withSettings([
      {'key': 'n', 'label': 'N', 'type': 'string'},
    ]),
    _missing,
    'settings[0].default',
  );
  b.bad(
    'settings-default-null',
    'A null default counts as missing.',
    _withSettings([_str('s', null)]),
    _missing,
    'settings[0].default',
  );
  b.bad(
    'settings-password-type',
    'A password setting (spec: Password setting rejected).',
    _withSettings([
      {'key': 'pw', 'label': 'Password', 'type': 'password', 'default': ''},
    ]),
    _setting,
    'settings[0].type',
  );
  b.bad(
    'settings-unknown-type',
    'An unknown setting type.',
    _withSettings([
      {'key': 'n', 'label': 'N', 'type': 'float', 'default': 1},
    ]),
    _setting,
    'settings[0].type',
  );
  b.bad(
    'settings-type-wrong-case',
    'Setting types are case sensitive.',
    _withSettings([
      {'key': 'n', 'label': 'N', 'type': 'String', 'default': 'x'},
    ]),
    _setting,
    'settings[0].type',
  );
  b.bad(
    'settings-key-missing',
    'A setting without key.',
    _withSettings([
      {'label': 'N', 'type': 'string', 'default': 'x'},
    ]),
    _missing,
    'settings[0].key',
  );
  b.bad(
    'settings-label-missing',
    'A setting without label.',
    _withSettings([
      {'key': 'n', 'type': 'string', 'default': 'x'},
    ]),
    _missing,
    'settings[0].label',
  );
  b.bad(
    'settings-type-missing',
    'A setting without type.',
    _withSettings([
      {'key': 'n', 'label': 'N', 'default': 'x'},
    ]),
    _missing,
    'settings[0].type',
  );
  b.bad(
    'settings-not-an-array',
    'settings must be an array.',
    _m((m, p) => m['settings'] = {'key': 'a'}),
    _invalid,
    'settings',
  );
  b.bad(
    'settings-entry-not-an-object',
    'A settings entry must be an object.',
    _withSettings(['region']),
    _invalid,
    'settings[0]',
  );
  b.bad(
    'settings-key-not-a-string',
    'A setting key must be a string.',
    _withSettings([_str('s')..['key'] = 1]),
    _invalid,
    'settings[0].key',
  );
  for (final (name, key) in const [
    ('digit-first', '1abc'),
    ('hyphen', 'a-b'),
    ('space', 'a b'),
    ('dot', 'a.b'),
    ('underscore-first', '_abc'),
    ('empty', ''),
    ('non-ascii', 'clé'),
  ]) {
    b.bad(
      'settings-key-invalid-$name',
      'Setting key ${jsonEncode(key)} does not match [A-Za-z][A-Za-z0-9_]*.',
      _withSettings([_str(key)]),
      _setting,
      'settings[0].key',
    );
  }
  b.ok(
    'settings-key-underscore-and-capitals',
    'Letters, digits and underscores after the first letter.',
    _withSettings([_str('Max_Items_2')]),
  );
  b.ok(
    'settings-key-maximum-length',
    'A setting key of exactly 40 characters.',
    _withSettings([_str('k' * 40)]),
  );
  b.bad(
    'settings-key-too-long',
    'A setting key of 41 characters.',
    _withSettings([_str('k' * 41)]),
    _setting,
    'settings[0].key',
  );
  b.bad(
    'settings-key-duplicate',
    'Two settings with the same key; the second is reported.',
    _withSettings([_str('a'), _str('b'), _str('a')]),
    _setting,
    'settings[2].key',
  );
  b.ok(
    'settings-keys-are-case-sensitive',
    'a and A are different keys.',
    _withSettings([_str('a'), _str('A')]),
  );
  b.ok(
    'settings-label-maximum-length',
    'A label of exactly 40 characters.',
    _withSettings([_str('a')..['label'] = 'l' * 40]),
  );
  b.bad(
    'settings-label-too-long',
    'A label of 41 characters.',
    _withSettings([_str('a')..['label'] = 'l' * 41]),
    _setting,
    'settings[0].label',
  );
  b.bad(
    'settings-label-empty',
    'An empty label.',
    _withSettings([_str('a')..['label'] = '']),
    _setting,
    'settings[0].label',
  );
  b.bad(
    'settings-label-whitespace-only',
    'A label of only spaces.',
    _withSettings([_str('a')..['label'] = '  ']),
    _setting,
    'settings[0].label',
  );
  b.bad(
    'settings-label-control-character',
    'A newline in a label.',
    _withSettings([_str('a')..['label'] = 'a\nb']),
    _setting,
    'settings[0].label',
  );
  b.ok(
    'settings-maximum-count',
    'Exactly 30 settings.',
    _withSettings([for (var i = 0; i < 30; i++) _str('k$i')]),
  );
  b.bad(
    'settings-too-many',
    '31 settings; the error names the list.',
    _withSettings([for (var i = 0; i < 31; i++) _str('k$i')]),
    _setting,
    'settings',
  );
  b.bad(
    'settings-enum-options-missing',
    'An enum setting without options.',
    _withSettings([
      {'key': 'e', 'label': 'E', 'type': 'enum', 'default': 'a'},
    ]),
    _missing,
    'settings[0].options',
  );
  b.bad2(
    'settings-enum-options-empty',
    'An enum setting with an empty options list; the default then matches '
        'no option either.',
    _withSettings([_enumSetting(options: [], def: 'a')]),
    [(_setting, 'settings[0].options'), (_setting, 'settings[0].default')],
  );
  b.bad(
    'settings-enum-options-not-an-array',
    'options must be an array.',
    _withSettings([_enumSetting(options: 'us')]),
    _invalid,
    'settings[0].options',
  );
  b.bad(
    'settings-enum-option-not-an-object',
    'An option must be an object.',
    _withSettings([
      _enumSetting(options: ['us']),
    ]),
    _invalid,
    'settings[0].options[0]',
  );
  b.bad(
    'settings-enum-option-value-missing',
    'An option without value.',
    _withSettings([
      _enumSetting(
        options: [
          {'label': 'US'},
        ],
      ),
    ]),
    _missing,
    'settings[0].options[0].value',
  );
  b.bad(
    'settings-enum-option-label-missing',
    'An option without label.',
    _withSettings([
      _enumSetting(
        options: [
          {'value': 'us'},
        ],
      ),
    ]),
    _missing,
    'settings[0].options[0].label',
  );
  b.bad(
    'settings-enum-option-value-duplicate',
    'Two options with the same value; the second is reported.',
    _withSettings([
      _enumSetting(
        options: [
          {'value': 'us', 'label': 'US'},
          {'value': 'us', 'label': 'Again'},
        ],
      ),
    ]),
    _setting,
    'settings[0].options[1].value',
  );
  b.bad(
    'settings-enum-option-value-empty',
    'An empty option value.',
    _withSettings([
      _enumSetting(
        options: [
          {'value': '', 'label': 'None'},
        ],
        def: '',
      ),
    ]),
    _setting,
    'settings[0].options[0].value',
  );
  b.ok(
    'settings-enum-option-value-maximum-length',
    'An option value of exactly 100 characters.',
    _withSettings([
      _enumSetting(
        options: [
          {'value': 'v' * 100, 'label': 'Long'},
        ],
        def: 'v' * 100,
      ),
    ]),
  );
  b.bad(
    'settings-enum-option-value-too-long',
    'An option value of 101 characters.',
    _withSettings([
      _enumSetting(
        options: [
          {'value': 'v' * 101, 'label': 'Long'},
        ],
        def: 'v' * 101,
      ),
    ]),
    _setting,
    'settings[0].options[0].value',
  );
  b.bad(
    'settings-enum-option-label-too-long',
    'An option label of 41 characters.',
    _withSettings([
      _enumSetting(
        options: [
          {'value': 'a', 'label': 'l' * 41},
        ],
        def: 'a',
      ),
    ]),
    _setting,
    'settings[0].options[0].label',
  );
  b.ok(
    'settings-enum-maximum-options',
    'Exactly 50 options.',
    _withSettings([
      _enumSetting(
        options: [
          for (var i = 0; i < 50; i++) {'value': 'v$i', 'label': 'V$i'},
        ],
        def: 'v0',
      ),
    ]),
  );
  b.bad(
    'settings-enum-too-many-options',
    '51 options; the error names the options list.',
    _withSettings([
      _enumSetting(
        options: [
          for (var i = 0; i < 51; i++) {'value': 'v$i', 'label': 'V$i'},
        ],
        def: 'v0',
      ),
    ]),
    _setting,
    'settings[0].options',
  );
  b.bad(
    'settings-enum-default-not-an-option',
    'An enum default that is not one of the option values.',
    _withSettings([_enumSetting(def: 'fr')]),
    _setting,
    'settings[0].default',
  );
  b.bad(
    'settings-enum-default-not-a-string',
    'An enum default must be a string.',
    _withSettings([_enumSetting(def: 1)]),
    _setting,
    'settings[0].default',
  );
  b.ok(
    'settings-options-ignored-for-other-types',
    'options on a non-enum setting are ignored.',
    _withSettings([_str('a')..['options'] = 'anything']),
  );
  b.bad2(
    'settings-every-error-is-reported',
    'Errors in different settings are all reported.',
    _withSettings([
      _str('1bad'),
      {'key': 'ok', 'label': 'Ok', 'type': 'boolean', 'default': 'no'},
    ]),
    [(_setting, 'settings[0].key'), (_setting, 'settings[1].default')],
  );
}

void _fileRefs(_Builder b) {
  b.bad(
    'bundle-missing',
    'bundle is required.',
    _m((m, p) => m.remove('bundle')),
    _missing,
    'bundle',
  );
  b.bad(
    'bundle-not-an-object',
    'bundle must be an object.',
    _m((m, p) => m['bundle'] = 'plugin.js'),
    _invalid,
    'bundle',
  );
  b.bad(
    'bundle-file-missing',
    'bundle.file is required.',
    _m((m, p) => m['bundle'] = {'sha256': dummySha256}),
    _missing,
    'bundle.file',
  );
  b.bad(
    'bundle-sha256-missing',
    'bundle.sha256 is required by the manifest rules (the install pipeline '
        'reports package.hash-missing for it first; see package.json).',
    _m((m, p) => m['bundle'] = {'file': 'plugin.js'}),
    _missing,
    'bundle.sha256',
  );
  b.bad(
    'bundle-file-not-a-string',
    'bundle.file must be a string.',
    _m((m, p) => m['bundle'] = {'file': 1, 'sha256': dummySha256}),
    _invalid,
    'bundle.file',
  );
  b.bad(
    'icon-not-an-object',
    'icon, when present, must be an object.',
    _m((m, p) => m['icon'] = 'icon.png'),
    _invalid,
    'icon',
  );
  b.bad(
    'icon-file-missing',
    'icon.file is required when icon is present.',
    _m((m, p) => m['icon'] = {'sha256': dummySha256}),
    _missing,
    'icon.file',
  );
  b.bad(
    'icon-sha256-missing',
    'icon.sha256 is required when icon is present.',
    _m((m, p) => m['icon'] = {'file': 'icon.png'}),
    _missing,
    'icon.sha256',
  );
}

void _unknownFields(_Builder b) {
  b.ok(
    'unknown-top-level-field',
    'Unknown members are accepted (and covered by the signature).',
    _m((m, p) => m['homepage'] = 'https://example.org'),
  );
  b.ok(
    'unknown-nested-fields',
    'Unknown members inside author, permissions and bundle are accepted.',
    _m((m, p) {
      (m['author']! as Map<String, Object?>)['email'] = 'a@example.org';
      p['future'] = true;
      (m['bundle']! as Map<String, Object?>)['size'] = 10;
    }),
  );
  b.ok(
    'unknown-field-named-proto',
    '__proto__, constructor and prototype are ordinary member names.',
    Content.text(
      _text(_base()).replaceFirst(
        '{',
        '{"__proto__":{"admin":true},"constructor":1,"prototype":2,',
      ),
    ),
  );
  b.ok(
    'unknown-field-empty-name',
    'The empty string is a valid member name.',
    _m((m, p) => m[''] = 1),
  );
  b.ok(
    'unknown-field-any-json-value',
    'An unknown member may hold any JSON value, including null and nested '
        'structures.',
    _m((m, p) {
      m['extra'] = {
        'a': [
          1,
          2.5,
          null,
          true,
          'x',
          {'b': <Object?>[]},
        ],
      };
      m['nothing'] = null;
    }),
  );
}

void _strictReader(_Builder b) {
  final text = _text(_base());
  final withNonAscii = _text(_base()..['description'] = 'café 中文 \u{1F600}');
  b.ok(
    'reader-non-ascii-text',
    'Valid UTF-8 with accented, CJK and astral characters.',
    Content.text(withNonAscii),
  );
  b.ok(
    'reader-escapes',
    'JSON escapes including a unicode escape, a surrogate pair and a solidus.',
    Content.text(
      text.replaceFirst(
        'Example Catalog',
        r'Ex\u0061mple \ud83d\ude00 \/ \"q\" \\',
      ),
    ),
  );
  b.ok(
    'reader-whitespace-around-tokens',
    'Space, tab, line feed and carriage return are JSON whitespace.',
    Content.text(' \t\r\n${text.replaceAll(',', ' ,\n\t')} \r\n'),
  );
  b.ok(
    'reader-bom-character-inside-string',
    'U+FEFF inside a string value is ordinary text; only a leading BOM is '
        'rejected.',
    _m((m, p) => m['description'] = 'a﻿b'),
  );
  b.ok(
    'reader-maximum-size',
    'A manifest of exactly 262144 bytes (padded with trailing spaces).',
    Content.json(_base(), padTo: 256 * 1024),
  );
  b.bad(
    'reader-over-maximum-size',
    'A manifest of 262145 bytes.',
    Content.json(_base(), padTo: 256 * 1024 + 1),
    _tooLarge,
    'manifest.json',
  );
  b.ok(
    'reader-maximum-depth',
    'Nesting 32 deep (the top-level object counts as 1).',
    _m((m, p) => m['x'] = _nested(31)),
  );
  b.bad(
    'reader-over-maximum-depth',
    'Nesting 33 deep.',
    _m((m, p) => m['x'] = _nested(32)),
    _malformed,
    null,
  );
  b.ok(
    'reader-safe-integer-boundary',
    'The largest safe integer in an unknown member.',
    Content.text(
      text.replaceFirst('{', '{"n":9007199254740991,"m":-9007199254740991,'),
    ),
  );
  b.bad(
    'reader-integer-over-safe-range',
    '9007199254740992 cannot be represented exactly by every reader.',
    Content.text(text.replaceFirst('{', '{"n":9007199254740992,')),
    _malformed,
    null,
  );
  b.bad(
    'reader-integer-far-over-safe-range',
    'A 20 digit integer.',
    Content.text(text.replaceFirst('{', '{"n":12345678901234567890,')),
    _malformed,
    null,
  );
  b.bad(
    'reader-number-out-of-range',
    '1e999 is not finite.',
    Content.text(text.replaceFirst('{', '{"n":1e999,')),
    _malformed,
    null,
  );
  b.ok(
    'reader-fractions-and-exponents',
    'Finite numbers with fractions and exponents in an unknown member.',
    Content.text(text.replaceFirst('{', '{"n":[1.5,-0.25,1e3,2E-2,-0],')),
  );

  // Encoding.
  b.bad(
    'reader-utf8-bom',
    'A UTF-8 byte order mark before the JSON.',
    Content.bytes([0xEF, 0xBB, 0xBF, ...utf8.encode(text)]),
    _encoding,
    null,
  );
  b.bad(
    'reader-invalid-utf8-continuation',
    'A lone continuation byte 0x80 in a string.',
    _splice(text, 'Example Catalog', [0x80]),
    _encoding,
    null,
  );
  b.bad(
    'reader-invalid-utf8-lead-byte',
    'The byte 0xFF can never appear in UTF-8.',
    _splice(text, 'Example Catalog', [0xFF]),
    _encoding,
    null,
  );
  b.bad(
    'reader-overlong-utf8-slash',
    'The overlong encoding C0 AF of "/".',
    _splice(text, 'Example Catalog', [0xC0, 0xAF]),
    _encoding,
    null,
  );
  b.bad(
    'reader-overlong-utf8-three-bytes',
    'The overlong encoding E0 80 AF of "/".',
    _splice(text, 'Example Catalog', [0xE0, 0x80, 0xAF]),
    _encoding,
    null,
  );
  b.bad(
    'reader-utf8-encoded-surrogate',
    'U+D800 encoded directly (ED A0 80).',
    _splice(text, 'Example Catalog', [0xED, 0xA0, 0x80]),
    _encoding,
    null,
  );
  b.bad(
    'reader-utf8-above-unicode',
    'A sequence above U+10FFFF (F4 90 80 80).',
    _splice(text, 'Example Catalog', [0xF4, 0x90, 0x80, 0x80]),
    _encoding,
    null,
  );
  b.bad(
    'reader-utf8-truncated-sequence',
    'A three-byte sequence cut short by the closing quote.',
    _splice(text, 'Example Catalog', [0xE2, 0x82]),
    _encoding,
    null,
  );
  b.ok(
    'reader-utf8-four-byte-sequence',
    'A valid four-byte sequence (U+1F600) written as raw UTF-8.',
    _splice(text, 'Example Catalog', [0xF0, 0x9F, 0x98, 0x80]),
  );
  b.bad(
    'reader-escaped-lone-high-surrogate',
    r'"\ud800" is not a Unicode scalar value.',
    Content.text(text.replaceFirst('Example Catalog', r'\ud800')),
    _encoding,
    null,
  );
  b.bad(
    'reader-escaped-lone-low-surrogate',
    r'"\udc00" alone.',
    Content.text(text.replaceFirst('Example Catalog', r'\udc00')),
    _encoding,
    null,
  );
  b.bad(
    'reader-escaped-surrogates-wrong-order',
    r'A low surrogate before a high one.',
    Content.text(text.replaceFirst('Example Catalog', r'\ude00\ud83d')),
    _encoding,
    null,
  );

  // Duplicate keys.
  b.bad(
    'duplicate-top-level-key',
    'id appears twice with different values (spec: Duplicate key rejected).',
    Content.text(text.replaceFirst('{', '{"id":"org.other.thing",')),
    _duplicate,
    'id',
  );
  b.bad(
    'duplicate-key-same-value',
    'A repeated key is rejected even when both values are equal.',
    Content.text(text.replaceFirst('{', '{"id":"org.example.catalog",')),
    _duplicate,
    'id',
  );
  b.bad(
    'duplicate-key-escaped-spelling',
    r'"id" and "id" are the same key once unescaped.',
    Content.text(text.replaceFirst('{', r'{"id":"org.other.thing",')),
    _duplicate,
    'id',
  );
  b.bad(
    'duplicate-nested-key',
    'permissions.network appears twice, the first with an unsafe host.',
    Content.text(
      text.replaceFirst(
        '"permissions":{',
        '"permissions":{"network":["a.com"],',
      ),
    ),
    _duplicate,
    'permissions.network',
  );
  b.bad(
    'duplicate-key-in-array-element',
    'A repeated key inside an object in an array.',
    Content.text(
      _text(_withSettings([_str('a')]))
          .replaceFirst('"settings":[{', '"settings":[{"key":"b",'),
    ),
    _duplicate,
    'settings[0].key',
  );
  b.bad(
    'duplicate-key-in-unknown-member',
    'Duplicates are rejected in members the host does not know.',
    Content.text(text.replaceFirst('{', '{"x":{"a":1,"a":2},')),
    _duplicate,
    'x.a',
  );
  b.ok(
    'same-key-in-different-objects',
    'The same key in different objects is not a duplicate.',
    Content.text(text.replaceFirst('{', '{"x":{"a":1},"y":{"a":2},')),
  );

  // Syntax.
  b.bad(
    'syntax-empty-input',
    'Zero bytes.',
    const Content.text(''),
    _malformed,
    null,
  );
  b.bad(
    'syntax-whitespace-only',
    'Only whitespace.',
    const Content.text(' \n '),
    _malformed,
    null,
  );
  b.bad(
    'syntax-truncated',
    'The text is cut off in the middle.',
    Content.text(text.substring(0, text.length - 20)),
    _malformed,
    null,
  );
  b.bad(
    'syntax-trailing-comma-object',
    'A trailing comma in an object.',
    Content.text(
      text.replaceFirst('"secureStorage":false', '"secureStorage":false,'),
    ),
    _malformed,
    null,
  );
  b.bad(
    'syntax-trailing-comma-array',
    'A trailing comma in an array.',
    Content.text(text.replaceFirst('["search"]', '["search",]')),
    _malformed,
    null,
  );
  b.bad(
    'syntax-comment',
    'A comment.',
    Content.text('/* c */$text'),
    _malformed,
    null,
  );
  b.bad(
    'syntax-line-comment',
    'A line comment after the value.',
    Content.text('$text // c'),
    _malformed,
    null,
  );
  b.bad(
    'syntax-single-quotes',
    'Single-quoted strings.',
    Content.text(text.replaceFirst('"search"', "'search'")),
    _malformed,
    null,
  );
  b.bad(
    'syntax-unquoted-key',
    'An unquoted member name.',
    Content.text(text.replaceFirst('"id":', 'id:')),
    _malformed,
    null,
  );
  b.bad(
    'syntax-nan',
    'NaN is not JSON.',
    Content.text(text.replaceFirst('{', '{"n":NaN,')),
    _malformed,
    null,
  );
  b.bad(
    'syntax-infinity',
    'Infinity is not JSON.',
    Content.text(text.replaceFirst('{', '{"n":Infinity,')),
    _malformed,
    null,
  );
  b.bad(
    'syntax-leading-zero',
    'A number with a leading zero.',
    Content.text(text.replaceFirst('{', '{"n":01,')),
    _malformed,
    null,
  );
  b.bad(
    'syntax-plus-sign',
    'A number with a leading plus.',
    Content.text(text.replaceFirst('{', '{"n":+1,')),
    _malformed,
    null,
  );
  b.bad(
    'syntax-bare-dot-number',
    'A number without a leading digit.',
    Content.text(text.replaceFirst('{', '{"n":.5,')),
    _malformed,
    null,
  );
  b.bad(
    'syntax-hex-number',
    'A hexadecimal number.',
    Content.text(text.replaceFirst('{', '{"n":0x10,')),
    _malformed,
    null,
  );
  b.bad(
    'syntax-undefined',
    'undefined is not JSON.',
    Content.text(text.replaceFirst('{', '{"n":undefined,')),
    _malformed,
    null,
  );
  b.bad(
    'syntax-capitalised-literal',
    'True with a capital T.',
    Content.text(text.replaceFirst('false', 'False')),
    _malformed,
    null,
  );
  b.bad(
    'syntax-invalid-escape',
    r'The escape \x41 is not JSON.',
    Content.text(text.replaceFirst('Example Catalog', r'\x41')),
    _malformed,
    null,
  );
  b.bad(
    'syntax-truncated-unicode-escape',
    r'The escape \u12 has too few digits.',
    Content.text(text.replaceFirst('Example Catalog', r'\u12')),
    _malformed,
    null,
  );
  b.bad(
    'syntax-raw-newline-in-string',
    'An unescaped line feed inside a string.',
    Content.text(text.replaceFirst('Example Catalog', 'Example\nCatalog')),
    _malformed,
    null,
  );
  b.bad(
    'syntax-raw-control-in-string',
    'An unescaped U+0001 inside a string.',
    Content.text(text.replaceFirst('Example Catalog', 'Example\u0001Catalog')),
    _malformed,
    null,
  );
  b.bad(
    'syntax-non-breaking-space-as-whitespace',
    'U+00A0 is not JSON whitespace.',
    Content.text(text.replaceFirst('{', '{ ')),
    _malformed,
    null,
  );
  b.bad(
    'syntax-trailing-data',
    'Extra text after the object.',
    Content.text('$text x'),
    _malformed,
    null,
  );
  b.bad(
    'syntax-two-documents',
    'Two objects in a row.',
    Content.text('$text$text'),
    _malformed,
    null,
  );
  b.bad(
    'syntax-trailing-nul',
    'A NUL byte after the object.',
    Content.bytes([...utf8.encode(text), 0]),
    _malformed,
    null,
  );
  b.bad(
    'syntax-missing-colon',
    'A member without a colon.',
    Content.text(text.replaceFirst('"id":', '"id"')),
    _malformed,
    null,
  );
  b.bad(
    'syntax-non-string-key',
    'A number as member name.',
    Content.text(text.replaceFirst('"id":', '1:')),
    _malformed,
    null,
  );
  for (final (name, value) in const [
    ('array', '[]'),
    ('array-of-manifests', '[{}]'),
    ('string', '"manifest"'),
    ('number', '42'),
    ('true', 'true'),
    ('null', 'null'),
  ]) {
    b.bad(
      'toplevel-$name',
      'The top level must be an object, not $value.',
      Content.text(value),
      _malformed,
      null,
    );
  }
  b.bad2(
    'toplevel-empty-object',
    'An empty object misses every required member.',
    <String, Object?>{},
    [
      (_missing, 'id'),
      (_missing, 'name'),
      (_missing, 'version'),
      (_missing, 'description'),
      (_missing, 'apiVersion'),
      (_missing, 'author'),
      (_missing, 'capabilities'),
      (_missing, 'permissions'),
      (_missing, 'bundle'),
    ],
  );
}

List<Map<String, Object?>> _apiCompatibility() {
  final out = <Map<String, Object?>>[];
  void add(
    String name,
    String description,
    String host,
    String declared,
    String? code,
  ) => out.add({
    'name': name,
    'description': description,
    'host': host,
    'declared': declared,
    'expected': code == null ? {'ok': true} : {'ok': false, 'code': code},
  });
  const tooNew = 'package.api-too-new';
  const unsupported = 'package.api-unsupported';
  add(
    'same-version',
    'The declared API equals the host API.',
    '1.0',
    '1.0',
    null,
  );
  add('older-minor', 'Older minor is compatible (spec).', '1.3', '1.1', null);
  add('same-minor', 'The host minor itself is compatible.', '1.3', '1.3', null);
  add(
    'minor-zero-on-newer-host',
    'Minor 0 of the same major.',
    '1.3',
    '1.0',
    null,
  );
  add(
    'newer-minor',
    'Newer minor needs an app update (spec).',
    '1.3',
    '1.4',
    tooNew,
  );
  add(
    'newer-minor-by-one',
    'One minor above a 1.0 host.',
    '1.0',
    '1.1',
    tooNew,
  );
  add('newer-major', 'Newer major needs an app update.', '1.3', '2.0', tooNew);
  add(
    'newer-major-low-minor',
    'A newer major wins over a lower minor.',
    '1.3',
    '2.0',
    tooNew,
  );
  add('much-newer-major', 'A far newer major.', '1.0', '99.99', tooNew);
  add(
    'retired-major',
    'Retired major (spec: host 2.x, plugin 1.2).',
    '2.0',
    '1.2',
    unsupported,
  );
  add(
    'retired-major-higher-minor',
    'A retired major stays retired whatever its minor.',
    '2.0',
    '1.9',
    unsupported,
  );
  add(
    'retired-major-zero',
    'Major 0 against a 1.0 host.',
    '1.0',
    '0.9',
    unsupported,
  );
  add(
    'retired-major-zero-zero',
    'API 0.0 against a 1.0 host.',
    '1.0',
    '0.0',
    unsupported,
  );
  add(
    'multi-digit-minor-newer',
    'Minors compare as numbers: 10 is above 9.',
    '1.9',
    '1.10',
    tooNew,
  );
  add(
    'multi-digit-minor-older',
    'Minors compare as numbers: 9 is below 10.',
    '1.10',
    '1.9',
    null,
  );
  add(
    'multi-digit-major-newer',
    'Majors compare as numbers: 10 is above 2.',
    '2.0',
    '10.0',
    tooNew,
  );
  add(
    'multi-digit-major-older',
    'Majors compare as numbers: 2 is below 10.',
    '10.0',
    '2.5',
    unsupported,
  );
  return out;
}
