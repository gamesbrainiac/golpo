/// Source of truth of `vectors/host-services.json` (task REF-113 of
/// add-reference-plugins): which `host` members a manifest is granted, and
/// what `host.storage`, `host.secureStorage` and `host.settings` answer
/// (plugin-host-api spec, "Host API surface and versioning", "Private
/// key-value storage", "Private secure storage", "Settings and logging
/// services"; `packages/golpo_plugin_host/doc/host-api-v1.md` sections 3.1,
/// 3.5, 3.7 and 3.8). Plain data, written by hand from the spec and the
/// host API document; see `vectors/README.md` ("host-services.json") for the
/// schema and how to run a case.
///
/// The app runs every case through its real services
/// (`packages/golpo_plugin_host/test/services/host_services_vectors_test.dart`);
/// the plugin SDK runs them through its mock host
/// (`packages/plugin_sdk/test/mock-permissions.test.ts`).
library;

import 'dart:convert';

import 'vectors_support.dart';

/// The limits the cases assume; equal to the constants of
/// `packages/golpo_plugin_host/lib/src/policy.dart` (a test checks it).
const hostServicesLimits = <String, int>{
  'pluginStorageQuotaBytes': 1024 * 1024,
  'storageEntryOverheadBytes': 64,
  'maxStorageKeyChars': 256,
  'maxStorageEntries': 1000,
  'maxPluginValueDepth': 32,
  'maxSecureStorageEntries': 32,
  'maxSecureStorageValueBytes': 8192,
  'maxSecureStorageKeyChars': 64,
  'secureStorageLockedRetryAfterSeconds': 60,
  'maxCryptoRandomBytes': 1024,
  'maxCryptoHashInputBytes': 64 * 1024,
};

const _pluginId = 'org.example.alpha';
const _otherPluginId = 'org.example.beta';

const _quota = 1024 * 1024;
const _overhead = 64;

// ---- verdicts ---------------------------------------------------------------

Map<String, Object?> _ok([Object? result]) => {'ok': true, 'result': result};

Map<String, Object?> _refused(
  String code,
  String reason, {
  int? retryAfterSeconds,
}) => {
  'ok': false,
  'code': code,
  'reason': reason,
  'retryAfterSeconds': ?retryAfterSeconds,
};

final _invalid = _refused('plugin-fault', 'invalid-argument');
final _quotaRefused = _refused('plugin-fault', 'storage-quota');
final _locked = _refused(
  'rate-limited',
  'secure-storage-locked',
  retryAfterSeconds: 60,
);
final _unavailable = _refused('plugin-fault', 'secure-storage-unavailable');

/// A string of [count] copies of [unit] (see the README, "Repeated
/// strings").
Map<String, Object?> _rep(String unit, int count) => {
  r'$repeat': unit,
  'count': count,
};

/// [depth] arrays nested inside each other around [inner].
Object? _nested(int depth, Object? inner) {
  Object? v = inner;
  for (var i = 0; i < depth; i++) {
    v = [v];
  }
  return v;
}

// ---- steps ------------------------------------------------------------------

Map<String, Object?> _call(
  String member,
  List<Object?> args,
  Map<String, Object?> expected, {
  bool other = false,
}) => {
  'call': member,
  'args': args,
  if (other) 'plugin': 'other',
  'expected': expected,
};

/// A call whose arguments are given as the exact JSON text the sandbox
/// sends, for cases where the number text matters (see the README).
Map<String, Object?> _callJson(
  String member,
  String argsJson,
  Map<String, Object?> expected,
) => {'call': member, 'argsJson': argsJson, 'expected': expected};

Map<String, Object?> _used(int bytes, {bool other = false}) => {
  'usedBytes': bytes,
  if (other) 'plugin': 'other',
};

Map<String, Object?> _fill(
  String member,
  String keyPrefix,
  int count,
  Object? value,
) => {
  'fill': {
    'member': member,
    'keyPrefix': keyPrefix,
    'count': count,
    'value': value,
  },
};

Map<String, Object?> _store(String state) => {'secureStore': state};

Map<String, Object?> _case(
  String name,
  String description,
  List<Map<String, Object?>> steps, {
  Map<String, Object?> extra = const {},
}) => {'name': name, 'description': description, ...extra, 'steps': steps};

// ---- the grant table --------------------------------------------------------

const _always = [
  'apiVersion',
  'PluginError',
  'log.debug',
  'log.info',
  'log.warn',
  'log.error',
];
const _storage = [
  'storage.get',
  'storage.set',
  'storage.remove',
  'storage.keys',
];
const _secure = [
  'secureStorage.get',
  'secureStorage.set',
  'secureStorage.remove',
];
const _auth = ['auth.openSignIn', 'auth.callbackUrl'];
const _settings = ['settings.get', 'settings.all'];
const _crypto = ['crypto.randomBytes', 'crypto.sha256'];

Map<String, Object?> _grant(
  String name,
  String description, {
  String apiVersion = '1.0',
  required List<String> capabilities,
  List<String> network = const [],
  bool secureStorage = false,
  required List<String>? members,
}) => {
  'name': name,
  'description': description,
  'manifest': {
    'apiVersion': apiVersion,
    'capabilities': capabilities,
    'network': network,
    'secureStorage': secureStorage,
  },
  'expected': members == null
      ? {'ok': false}
      : {'ok': true, 'apiVersion': apiVersion, 'members': members},
};

List<Map<String, Object?>> _grants() => [
  _grant(
    'no network, no secure storage, no account',
    'Section 3.1: only the members granted to every plugin.',
    capabilities: ['search'],
    members: [..._always, ..._storage, ..._settings, ..._crypto],
  ),
  _grant(
    'one network domain grants fetch',
    'Section 3.1: host.fetch needs permissions.network with a domain.',
    capabilities: ['search'],
    network: ['example.org'],
    members: [..._always, 'fetch', ..._storage, ..._settings, ..._crypto],
  ),
  _grant(
    'secureStorage false (spec)',
    'Spec "Secure storage absent": without the permission '
        'host.secureStorage does not exist.',
    capabilities: ['search', 'source'],
    network: ['example.org', '*.example.net'],
    members: [..._always, 'fetch', ..._storage, ..._settings, ..._crypto],
  ),
  _grant(
    'secureStorage true grants secure storage',
    'Section 3.7: granted only when permissions.secureStorage is true.',
    capabilities: ['search'],
    secureStorage: true,
    members: [..._always, ..._storage, ..._secure, ..._settings, ..._crypto],
  ),
  _grant(
    'account grants auth',
    'Section 3.6: host.auth exists only with the account capability.',
    capabilities: ['source', 'account'],
    network: ['store.example.org'],
    secureStorage: true,
    members: [
      ..._always,
      'fetch',
      ..._storage,
      ..._secure,
      ..._auth,
      ..._settings,
      ..._crypto,
    ],
  ),
  _grant(
    'account without network or secure storage',
    'Each grant is independent of the others.',
    capabilities: ['account'],
    members: [..._always, ..._storage, ..._auth, ..._settings, ..._crypto],
  ),
  _grant(
    'metadata plugin',
    'Capabilities other than account grant nothing.',
    capabilities: ['metadata'],
    network: ['openlibrary.org'],
    members: [..._always, 'fetch', ..._storage, ..._settings, ..._crypto],
  ),
  _grant(
    'texts and progress sync',
    'Capabilities other than account grant nothing.',
    capabilities: ['texts', 'progress-sync'],
    members: [..._always, ..._storage, ..._settings, ..._crypto],
  ),
  _grant(
    'a newer minor than the host',
    'Section 1: a plugin declaring API 1.2 is refused by a 1.1 host, so '
        'it has no host object at all.',
    apiVersion: '1.2',
    capabilities: ['search'],
    members: null,
  ),
  _grant(
    'another major',
    'Section 1: another major is never compatible.',
    apiVersion: '2.0',
    capabilities: ['search'],
    network: ['example.org'],
    members: null,
  ),
];

// ---- host.storage -----------------------------------------------------------

/// The quota size of an entry with ASCII [key] and a JSON text of
/// [jsonBytes] bytes.
int _entry(String key, int jsonBytes) => key.length + jsonBytes + _overhead;

List<Map<String, Object?>> _storageCases() {
  const astral = '\u{1F600}';
  // Every key of the entry-limit case, as `fill` writes them: k0 .. k999.
  final fillBytes = [for (var i = 0; i < 1000; i++) _entry('k$i', 1)]
      .reduce((a, b) => a + b);
  return [
    _case('round trip of JSON values', 'Section 3.5: any JSON value.', [
      _call('storage.set', [
        'k',
        {
          'a': [1, true, null, 'x'],
          'b': 1.5,
          'c': {'d': ''},
        },
      ], _ok()),
      _call(
        'storage.get',
        ['k'],
        _ok({
          'a': [1, true, null, 'x'],
          'b': 1.5,
          'c': {'d': ''},
        }),
      ),
      _call('storage.get', ['absent'], _ok()),
      _call('storage.keys', [], _ok(['k'])),
    ]),
    _case('set replaces', 'A second set of a key replaces its value.', [
      _call('storage.set', ['k', 1], _ok()),
      _call('storage.set', ['k', 'two'], _ok()),
      _call('storage.get', ['k'], _ok('two')),
      _call('storage.keys', [], _ok(['k'])),
      _used(_entry('k', 5)),
    ]),
    _case('remove', 'Section 3.5: remove of an absent key is ignored.', [
      _call('storage.set', ['k', null], _ok()),
      _call('storage.get', ['k'], _ok()),
      _call('storage.keys', [], _ok(['k'])),
      _call('storage.remove', ['k'], _ok()),
      _call('storage.keys', [], _ok(<Object?>[])),
      _call('storage.remove', ['k'], _ok()),
      _used(0),
    ]),
    _case(
      'keys in UTF-16 code unit order',
      'Section 3.5: keys() is in UTF-16 code unit order, which puts an '
          'astral character before U+FFFF.',
      [
        for (final k in ['b', 'a', 'B', astral, '￿', 'aa'])
          _call('storage.set', [k, 0], _ok()),
        _call('storage.keys', [], _ok(['B', 'a', 'aa', 'b', astral, '￿'])),
      ],
    ),
    _case('keys are case-sensitive', 'Section 3.5.', [
      _call('storage.set', ['Key', 1], _ok()),
      _call('storage.set', ['key', 2], _ok()),
      _call('storage.get', ['Key'], _ok(1)),
      _call('storage.get', ['KEY'], _ok()),
    ]),
    _case(
      'key length in UTF-16 code units',
      'Section 3.5: 1 to 256 UTF-16 code units (maxStorageKeyChars); an '
          'astral character counts two.',
      [
        _call('storage.set', [_rep('k', 256), 0], _ok()),
        _call('storage.set', [_rep('k', 257), 0], _invalid),
        _call('storage.set', [_rep(astral, 128), 0], _ok()),
        _call('storage.set', [_rep(astral, 129), 0], _invalid),
        _call('storage.set', ['', 0], _invalid),
        _call('storage.get', [_rep('k', 257)], _invalid),
        _call('storage.remove', [''], _invalid),
        _used(256 + 1 + _overhead + 128 * 4 + 1 + _overhead),
      ],
    ),
    _case(
      'bad keys',
      'Section 3.5: no NUL, no lone surrogate, and a key is a string.',
      [
        _call('storage.set', ['a\u0000b', 0], _invalid),
        _call('storage.set', ['\ud800', 0], _invalid),
        _call('storage.set', ['a\udc00', 0], _invalid),
        _call('storage.set', ['\ude00\ud83d', 0], _invalid),
        _call('storage.set', [1, 0], _invalid),
        _call('storage.set', [null, 0], _invalid),
        _call('storage.set', [
          ['k'],
          0,
        ], _invalid),
        _call('storage.get', [1], _invalid),
        _call('storage.remove', [null], _invalid),
        _call('storage.keys', [], _ok(<Object?>[])),
      ],
    ),
    _case(
      'argument counts',
      'Section 3.5: wrong argument count is invalid-argument.',
      [
        _call('storage.get', [], _invalid),
        _call('storage.get', ['a', 'b'], _invalid),
        _call('storage.set', ['k'], _invalid),
        _call('storage.set', ['k', 1, 2], _invalid),
        _call('storage.remove', [], _invalid),
        _call('storage.keys', ['x'], _invalid),
        _call('storage.keys', [], _ok(<Object?>[])),
      ],
    ),
    _case(
      'bad values',
      'Section 3.5: lone surrogates in strings or member names and nesting '
          'deeper than 32 levels (maxPluginValueDepth) are refused; a '
          'refused set changes nothing.',
      [
        _call('storage.set', ['k', 'a\ud800'], _invalid),
        _call('storage.set', [
          'k',
          ['ok', '\udfff'],
        ], _invalid),
        _call('storage.set', [
          'k',
          {'\ud800': 1},
        ], _invalid),
        _call('storage.set', ['k', _nested(33, 0)], _invalid),
        _call('storage.get', ['k'], _ok()),
        _call('storage.set', ['k', _nested(32, 0)], _ok()),
        _call('storage.set', ['k', _nested(33, null)], _invalid),
        _call('storage.set', ['k', _nested(33, <Object?>[])], _invalid),
        _call('storage.set', ['deep', _nested(32, <Object?>[])], _ok()),
        _call('storage.set', ['k2', _nested(32, <String, Object?>{})], _ok()),
        _call('storage.keys', [], _ok(['deep', 'k', 'k2'])),
      ],
    ),
    _case(
      'byte accounting',
      'Section 3.5: an entry counts the UTF-8 bytes of its key, the UTF-8 '
          'bytes of its value as compact JSON and 64 bytes '
          '(storageEntryOverheadBytes).',
      [
        _call('storage.set', ['k', 'v'], _ok()),
        _used(1 + 3 + 64),
        // key "é": 2 bytes; value "😀" as JSON: 6 bytes.
        _call('storage.set', ['é', astral], _ok()),
        _used(68 + 2 + 6 + 64),
        _call('storage.remove', ['é'], _ok()),
        _call('storage.remove', ['k'], _ok()),
        _used(0),
        // "a\"b\\\n\u0001" as JSON: 1+1+2+1+2+2+6+1 = 16 bytes.
        _call('storage.set', ['e', 'a"b\\\n\u0001'], _ok()),
        _used(1 + 16 + 64),
        _call('storage.remove', ['e'], _ok()),
        // {"a":[1,true,null]} is 19 bytes.
        _call('storage.set', [
          'o',
          {
            'a': [1, true, null],
          },
        ], _ok()),
        _used(1 + 19 + 64),
        _call('storage.remove', ['o'], _ok()),
        // A U+2028 and a DEL are not escaped: 3 + 1 + 2 bytes.
        _call('storage.set', ['s', ' \u007f'], _ok()),
        _used(1 + 6 + 64),
      ],
    ),
    _case(
      'byte accounting of numbers',
      'Numbers count as the host writes them back as JSON. The sandbox '
          'writes a number with Number::toString; an integer literal outside '
          'the signed 64-bit range (2^63 = "9223372036854776000" up to 1e21) '
          'is read by the host as a double and written back with ".0"; '
          '2^63 - 1024 ("9223372036854775000") stays an integer.',
      [
        _callJson('storage.set', '["a",100000000000000000000]', _ok()),
        _used(1 + 23 + 64),
        _callJson('storage.set', '["a",9223372036854775000]', _ok()),
        _used(1 + 19 + 64),
        _callJson('storage.set', '["a",9223372036854776000]', _ok()),
        _used(1 + 21 + 64),
        _callJson('storage.set', '["a",-9223372036854776000]', _ok()),
        _used(1 + 22 + 64),
        _callJson('storage.set', '["a",1e+21]', _ok()),
        _used(1 + 5 + 64),
        _callJson('storage.set', '["a",1.5]', _ok()),
        _used(1 + 3 + 64),
        _callJson('storage.set', '["a",1.23e-18]', _ok()),
        _used(1 + 8 + 64),
        _callJson('storage.set', '["a",-42]', _ok()),
        _used(1 + 3 + 64),
        _callJson('storage.set', '["a",[0.1,1e-7,2]]', _ok()),
        _used(1 + 12 + 64),
      ],
    ),
    _case(
      'quota: an entry of exactly 1 MiB fits',
      'Section 3.5: at most 1 MiB (pluginStorageQuotaBytes) in total.',
      [
        _call('storage.set', ['k', _rep('x', _quota - 1 - 2 - 64)], _ok()),
        _used(_quota),
        _call('storage.set', ['j', 0], _quotaRefused),
        _call('storage.keys', [], _ok(['k'])),
        _call('storage.set', ['k', 'small'], _ok()),
        _used(_entry('k', 7)),
      ],
    ),
    _case(
      'quota: one byte over is refused and changes nothing',
      'Section 3.5: a set that would go over fails and changes nothing.',
      [
        _call(
          'storage.set',
          ['k', _rep('x', _quota - 1 - 2 - 64 + 1)],
          {..._quotaRefused},
        ),
        _call('storage.get', ['k'], _ok()),
        _call('storage.keys', [], _ok(<Object?>[])),
        _used(0),
      ],
    ),
    _case(
      'quota: more than 1 MB (spec)',
      'Spec "Storage quota": writing more than 1 MB rejects with '
          'plugin-fault reason storage-quota.',
      [
        _call(
          'storage.set',
          ['big', _rep('x', 1024 * 1024 + 1)],
          {..._quotaRefused},
        ),
        _used(0),
      ],
    ),
    _case(
      'quota: replacing counts only the difference',
      'Section 3.5: replacing a value counts only the difference.',
      [
        _call('storage.set', ['a', _rep('x', _quota - 10 - 1 - 2 - 64)], _ok()),
        _used(_quota - 10),
        _call('storage.set', ['b', ''], _quotaRefused),
        _call('storage.set', ['a', _rep('x', _quota - 1 - 2 - 64)], _ok()),
        _used(_quota),
        _call('storage.set', [
          'a',
          _rep('x', _quota - 1 - 2 - 64 + 1),
        ], _quotaRefused),
        _used(_quota),
        _call('storage.remove', ['a'], _ok()),
        _call('storage.set', ['b', ''], _ok()),
        _used(_entry('b', 2)),
      ],
    ),
    _case(
      'quota: at most 1000 entries',
      'Section 3.5: at most 1000 entries (maxStorageEntries); replacing an '
          'entry does not add one.',
      [
        _fill('storage.set', 'k', 1000, 0),
        _used(fillBytes),
        _call('storage.set', ['new', 0], _quotaRefused),
        _call('storage.set', ['k5', 1], _ok()),
        _call('storage.keys', [], {'ok': true, 'length': 1000}),
        _call('storage.remove', ['k5'], _ok()),
        _call('storage.set', ['new', 0], _ok()),
        _call('storage.keys', [], {'ok': true, 'length': 1000}),
      ],
    ),
    _case(
      'plugins never share storage',
      'Section 3.5: the store is private to the plugin; the plugin id is '
          "always the host's.",
      [
        _call('storage.set', ['k', 1], _ok()),
        _call('storage.get', ['k'], _ok(), other: true),
        _call('storage.keys', [], _ok(<Object?>[]), other: true),
        _used(0, other: true),
        _call('storage.set', ['k', 2], _ok(), other: true),
        _call('storage.get', ['k'], _ok(1)),
        _call('storage.remove', ['k'], _ok(), other: true),
        _call('storage.get', ['k'], _ok(1)),
      ],
    ),
  ];
}

// ---- host.secureStorage -----------------------------------------------------

List<Map<String, Object?>> _secureCases() {
  const euro = '€';
  const astral = '\u{1F600}';
  return [
    _case('round trip', 'Section 3.7: string values.', [
      _call('secureStorage.set', ['token', 'abc'], _ok()),
      _call('secureStorage.get', ['token'], _ok('abc')),
      _call('secureStorage.get', ['absent'], _ok()),
      _call('secureStorage.set', ['token', ''], _ok()),
      _call('secureStorage.get', ['token'], _ok('')),
      _call('secureStorage.remove', ['token'], _ok()),
      _call('secureStorage.get', ['token'], _ok()),
      _call('secureStorage.remove', ['token'], _ok()),
    ]),
    _case(
      'key rule',
      'Section 3.7: keys are 1 to 64 (maxSecureStorageKeyChars) of A-Z, '
          'a-z, 0-9, "_" and "-".',
      [
        _call('secureStorage.set', ['A-z_09', 'v'], _ok()),
        _call('secureStorage.set', [_rep('k', 64), 'v'], _ok()),
        _call('secureStorage.set', [_rep('k', 65), 'v'], _invalid),
        _call('secureStorage.set', ['', 'v'], _invalid),
        _call('secureStorage.set', ['a.b', 'v'], _invalid),
        _call('secureStorage.set', ['a b', 'v'], _invalid),
        _call('secureStorage.set', ['é', 'v'], _invalid),
        _call('secureStorage.set', [
          'golpo.plugin.org.example.beta.token',
          'v',
        ], _invalid),
        _call('secureStorage.set', [1, 'v'], _invalid),
        _call('secureStorage.get', [null], _invalid),
        _call('secureStorage.remove', ['a/b'], _invalid),
        _call('secureStorage.get', ['A-z_09'], _ok('v')),
      ],
    ),
    _case(
      'value rule',
      'Section 3.7: a value is a string of at most 8 KiB of UTF-8 '
          '(maxSecureStorageValueBytes); over that is storage-quota.',
      [
        _call('secureStorage.set', ['a', 123], _invalid),
        _call('secureStorage.set', ['a', null], _invalid),
        _call('secureStorage.set', [
          'a',
          {'v': 'x'},
        ], _invalid),
        _call('secureStorage.set', ['a', 'x\ud800'], _invalid),
        _call('secureStorage.set', ['a', _rep('a', 8192)], _ok()),
        _call('secureStorage.set', ['b', _rep('a', 8193)], _quotaRefused),
        _call('secureStorage.set', ['c', _rep(euro, 2730)], _ok()),
        _call('secureStorage.set', ['d', _rep(euro, 2731)], _quotaRefused),
        _call('secureStorage.set', ['e', _rep(astral, 2048)], _ok()),
        _call('secureStorage.set', ['f', _rep(astral, 2049)], _quotaRefused),
        _call('secureStorage.get', ['b'], _ok()),
        _call('secureStorage.get', ['d'], _ok()),
      ],
    ),
    _case(
      'the key is checked before the value',
      'An invalid key is invalid-argument even with a value over the '
          'limit.',
      [
        _call('secureStorage.set', ['bad.key', _rep('a', 8193)], _invalid),
        _call('secureStorage.set', ['good', _rep('a', 8193)], _quotaRefused),
      ],
    ),
    _case(
      'argument counts',
      'Section 3.7: wrong argument count is invalid-argument.',
      [
        _call('secureStorage.get', [], _invalid),
        _call('secureStorage.get', ['a', 'b'], _invalid),
        _call('secureStorage.set', ['a'], _invalid),
        _call('secureStorage.set', ['a', 'b', 'c'], _invalid),
        _call('secureStorage.remove', [], _invalid),
      ],
    ),
    _case(
      'at most 32 entries',
      'Section 3.7: at most 32 entries (maxSecureStorageEntries); '
          'overwriting does not add one; the 33rd is storage-quota.',
      [
        _fill('secureStorage.set', 'k', 32, 'v'),
        _call('secureStorage.set', ['k32', 'v'], _quotaRefused),
        _call('secureStorage.get', ['k32'], _ok()),
        _call('secureStorage.set', ['k0', 'w'], _ok()),
        _call('secureStorage.get', ['k0'], _ok('w')),
        _call('secureStorage.remove', ['k1'], _ok()),
        _call('secureStorage.set', ['k32', 'v'], _ok()),
        _call('secureStorage.set', ['k33', 'v'], _quotaRefused),
      ],
    ),
    _case(
      'locked store',
      'Section 3.7: a locked keychain is rate-limited reason '
          'secure-storage-locked, retry after 60 seconds '
          '(secureStorageLockedRetryAfterSeconds); arguments are still '
          'checked first; nothing changes.',
      [
        _call('secureStorage.set', ['a', 'v'], _ok()),
        _store('locked'),
        _call('secureStorage.get', ['a'], _locked),
        _call('secureStorage.set', ['b', 'v'], _locked),
        _call('secureStorage.set', ['a', 'w'], _locked),
        _call('secureStorage.remove', ['a'], _locked),
        _call('secureStorage.get', ['bad.key'], _invalid),
        _call('secureStorage.set', ['a', 5], _invalid),
        _store('available'),
        _call('secureStorage.get', ['a'], _ok('v')),
        _call('secureStorage.get', ['b'], _ok()),
      ],
    ),
    _case(
      'unavailable store',
      'Section 3.7: no secure store on the device is plugin-fault reason '
          'secure-storage-unavailable.',
      [
        _store('unavailable'),
        _call('secureStorage.get', ['a'], _unavailable),
        _call('secureStorage.set', ['a', 'v'], _unavailable),
        _call('secureStorage.remove', ['a'], _unavailable),
        _store('available'),
        _call('secureStorage.get', ['a'], _ok()),
      ],
    ),
    _case(
      'plugins never share secure storage',
      'Section 3.7: another plugin cannot read a value.',
      [
        _call('secureStorage.set', ['token', 'mine'], _ok()),
        _call('secureStorage.get', ['token'], _ok(), other: true),
        _call('secureStorage.set', ['token', 'theirs'], _ok(), other: true),
        _call('secureStorage.get', ['token'], _ok('mine')),
        _fill('secureStorage.set', 'k', 31, 'v'),
        _call('secureStorage.set', ['x', 'v'], _ok(), other: true),
      ],
    ),
  ];
}

// ---- host.settings ----------------------------------------------------------

const _declared = [
  {'key': 'region', 'label': 'Region', 'type': 'string', 'default': 'us'},
  {
    'key': 'subtitles',
    'label': 'Subtitles',
    'type': 'boolean',
    'default': false,
  },
  {'key': 'speed', 'label': 'Speed', 'type': 'integer', 'default': 10},
  {
    'key': 'quality',
    'label': 'Quality',
    'type': 'enum',
    'default': 'high',
    'options': [
      {'value': 'low', 'label': 'Low'},
      {'value': 'high', 'label': 'High'},
    ],
  },
];

Map<String, Object?> _settingsCase(
  String name,
  String description, {
  List<Map<String, Object?>> settings = _declared,
  Map<String, Object?> stored = const {},
  required List<Map<String, Object?>> steps,
}) => _case(
  name,
  description,
  steps,
  extra: {'settings': settings, 'stored': stored},
);

List<Map<String, Object?>> _settingsCases() => [
  _settingsCase(
    'declared defaults',
    'Section 3.8: without a user value each setting has its default; all() '
        'is in declaration order.',
    steps: [
      _call('settings.get', ['region'], _ok('us')),
      _call('settings.get', ['subtitles'], _ok(false)),
      _call('settings.get', ['speed'], _ok(10)),
      _call('settings.get', ['quality'], _ok('high')),
      _call(
        'settings.all',
        [],
        _ok({
          'region': 'us',
          'subtitles': false,
          'speed': 10,
          'quality': 'high',
        }),
      ),
    ],
  ),
  _settingsCase(
    'user values that fit',
    'Section 3.8: a stored value is used when it fits the declared type.',
    stored: {'region': 'uk', 'subtitles': true, 'speed': -3, 'quality': 'low'},
    steps: [
      _call('settings.get', ['region'], _ok('uk')),
      _call('settings.get', ['subtitles'], _ok(true)),
      _call('settings.get', ['speed'], _ok(-3)),
      _call('settings.get', ['quality'], _ok('low')),
      _call(
        'settings.all',
        [],
        _ok({'region': 'uk', 'subtitles': true, 'speed': -3, 'quality': 'low'}),
      ),
    ],
  ),
  _settingsCase(
    'user values that do not fit',
    'Section 3.8: otherwise the declared default is used.',
    stored: {
      'region': 5,
      'subtitles': 'yes',
      'speed': 1.5,
      'quality': 'medium',
    },
    steps: [
      _call('settings.get', ['region'], _ok('us')),
      _call('settings.get', ['subtitles'], _ok(false)),
      _call('settings.get', ['speed'], _ok(10)),
      _call('settings.get', ['quality'], _ok('high')),
    ],
  ),
  _settingsCase(
    'more wrong types',
    'Section 3.8: null, a string for an integer and an enum label are not '
        'values of the declared type.',
    stored: {'region': null, 'subtitles': 0, 'speed': '7', 'quality': 'Low'},
    steps: [
      _call(
        'settings.all',
        [],
        _ok({
          'region': 'us',
          'subtitles': false,
          'speed': 10,
          'quality': 'high',
        }),
      ),
    ],
  ),
  _settingsCase(
    'undeclared key',
    'Section 3.8: an undeclared key gives null across the bridge (the spec '
        'says undefined; a host result is JSON), even when a value is '
        'stored for it; all() leaves it out.',
    stored: {'secret': 'x', 'region': 'uk'},
    steps: [
      _call('settings.get', ['secret'], _ok()),
      _call('settings.get', ['Region'], _ok()),
      _call('settings.get', [''], _ok()),
      _call(
        'settings.all',
        [],
        _ok({
          'region': 'uk',
          'subtitles': false,
          'speed': 10,
          'quality': 'high',
        }),
      ),
    ],
  ),
  _settingsCase(
    'no settings declared',
    'Section 3.8: all() of a plugin without settings is an empty object.',
    settings: const [],
    stored: {'region': 'uk'},
    steps: [
      _call('settings.all', [], _ok(<String, Object?>{})),
      _call('settings.get', ['region'], _ok()),
    ],
  ),
  _settingsCase(
    'argument rules',
    'Section 3.8: the key must be a string; all() takes no arguments.',
    steps: [
      _call('settings.get', [], _invalid),
      _call('settings.get', [1], _invalid),
      _call('settings.get', [null], _invalid),
      _call('settings.get', ['region', 'x'], _invalid),
      _call('settings.all', ['x'], _invalid),
    ],
  ),
];

// ---- host.crypto ------------------------------------------------------------

/// The standard base64 text of the bytes written as lower-case [hex]: the
/// known answers below are published hex digests, and `host.crypto` answers
/// in base64.
String _b64OfHex(String hex) => base64.encode([
  for (var i = 0; i < hex.length; i += 2)
    int.parse(hex.substring(i, i + 2), radix: 16),
]);

/// `{ ok: true, byteLength }`: canonical standard base64 text of that many
/// bytes (the bytes themselves are random).
Map<String, Object?> _bytesOk(int length) => {'ok': true, 'byteLength': length};

Map<String, Object?> _digest(String hex) => _ok(_b64OfHex(hex));

/// SHA-256 known answers. The empty string and "abc" are FIPS 180-4
/// examples (also in NIST's SHA examples); the 448-bit message is the
/// second NIST example; the RFC 7636 appendix B verifier gives the
/// appendix's challenge (`E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM` in
/// base64url). The multi-byte and boundary digests were computed with
/// `shasum -a 256`, independent of the code under test.
const _sha256Empty =
    'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855';
const _sha256Abc =
    'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad';
const _sha256Nist448 =
    '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1';
const _pkceVerifier = 'dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk';
const _pkceChallengeBase64 = 'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw+cM=';
const _multiByte = 'Gr\u00fc\u00dfe, \u4e16\u754c! \u{1F3A7}';
const _sha256MultiByte =
    'd45a0dd3d095e75d4c6968b94a81ef3f5b71ba4091ef28b9a31730f14893eb8a';
const _sha256A65536 =
    'bf718b6f653bebc184e1479f1935b8da974d701b893afcf49e701f3e2f9f9c5a';
const _sha256EAcute32768 =
    '80ad92d4f363d1af78eed07669eecdbb4410e28d38875188de8feeb30b98d6d9';
const _sha256Zero65535 =
    '9f797b60edaf440d5831da53c35f4d4847a2f55adc64cfe887a7bcfcd9eca495';

List<Map<String, Object?>> _cryptoCases() => [
  _case(
    'random bytes of every allowed size',
    'Section 3.10: randomBytes(length) gives the standard base64 text of '
        'exactly length bytes, for an integer from 1 to '
        'maxCryptoRandomBytes (1024).',
    [
      _call('crypto.randomBytes', [1], _bytesOk(1)),
      _call('crypto.randomBytes', [16], _bytesOk(16)),
      _call('crypto.randomBytes', [32], _bytesOk(32)),
      _call('crypto.randomBytes', [1024], _bytesOk(1024)),
    ],
  ),
  _case(
    'random length rules',
    'Section 3.10: a length that is not an integer, below 1 or above 1024 '
        'is refused, as are a missing or a second argument (no seed can '
        'be passed).',
    [
      _call('crypto.randomBytes', [0], _invalid),
      _call('crypto.randomBytes', [1025], _invalid),
      _call('crypto.randomBytes', [-1], _invalid),
      _call('crypto.randomBytes', [1.5], _invalid),
      _call('crypto.randomBytes', ['32'], _invalid),
      _call('crypto.randomBytes', [null], _invalid),
      _call('crypto.randomBytes', [true], _invalid),
      _call('crypto.randomBytes', [
        [32],
      ], _invalid),
      _call('crypto.randomBytes', [], _invalid),
      _call('crypto.randomBytes', [32, 'seed'], _invalid),
      _callJson('crypto.randomBytes', '[1e+21]', _invalid),
    ],
  ),
  _case(
    'SHA-256 known answers of strings',
    'Section 3.10: a string is hashed as its UTF-8 bytes; the answer is '
        'the standard base64 text of the 32-byte digest.',
    [
      _call('crypto.sha256', [''], _digest(_sha256Empty)),
      _call('crypto.sha256', ['abc'], _digest(_sha256Abc)),
      _call('crypto.sha256', [
        'abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq',
      ], _digest(_sha256Nist448)),
      _call('crypto.sha256', [_multiByte], _digest(_sha256MultiByte)),
      _call('crypto.sha256', [_pkceVerifier], _ok(_pkceChallengeBase64)),
    ],
  ),
  _case(
    'SHA-256 of bytes',
    'Section 3.10: {"base64": "..."} is hashed as its decoded bytes, so '
        'the bytes of a string hash like the string.',
    [
      _call('crypto.sha256', [
        {'base64': ''},
      ], _digest(_sha256Empty)),
      _call('crypto.sha256', [
        {'base64': 'YWJj'},
      ], _digest(_sha256Abc)),
      _call('crypto.sha256', [
        {'base64': base64.encode(utf8.encode(_multiByte))},
      ], _digest(_sha256MultiByte)),
    ],
  ),
  _case(
    'SHA-256 input size cap',
    'Section 3.10: at most maxCryptoHashInputBytes (65536) bytes, counted '
        'as UTF-8 bytes of a string (32769 two-byte characters are over '
        'though fewer than 65536 code units) or decoded bytes.',
    [
      _call('crypto.sha256', [_rep('a', 65536)], _digest(_sha256A65536)),
      _call('crypto.sha256', [_rep('a', 65537)], _invalid),
      _call('crypto.sha256', [
        _rep('\u00e9', 32768),
      ], _digest(_sha256EAcute32768)),
      _call('crypto.sha256', [_rep('\u00e9', 32769)], _invalid),
      _call('crypto.sha256', [
        {'base64': _rep('AAAA', 21845)},
      ], _digest(_sha256Zero65535)),
      _call('crypto.sha256', [
        {'base64': _rep('AAAA', 21846)},
      ], _invalid),
    ],
  ),
  _case(
    'SHA-256 argument rules',
    'Section 3.10: data is a string or exactly {"base64": "..."} with '
        'canonical standard base64 (padding required, no URL-safe '
        'alphabet, no whitespace, zero unused bits); a string with a lone '
        'surrogate has no UTF-8 form.',
    [
      _call('crypto.sha256', [], _invalid),
      _call('crypto.sha256', ['a', 'b'], _invalid),
      _call('crypto.sha256', [null], _invalid),
      _call('crypto.sha256', [1], _invalid),
      _call('crypto.sha256', [
        ['abc'],
      ], _invalid),
      _call('crypto.sha256', [<String, Object?>{}], _invalid),
      _call('crypto.sha256', [
        {'base64': 'YWJj', 'x': 1},
      ], _invalid),
      _call('crypto.sha256', [
        {'base64': 1},
      ], _invalid),
      _call('crypto.sha256', [
        {'text': 'abc'},
      ], _invalid),
      _call('crypto.sha256', [
        {'base64': 'YWI'},
      ], _invalid),
      _call('crypto.sha256', [
        {'base64': 'YQ'},
      ], _invalid),
      _call('crypto.sha256', [
        {'base64': '-_8='},
      ], _invalid),
      _call('crypto.sha256', [
        {'base64': 'YW Jj'},
      ], _invalid),
      _call('crypto.sha256', [
        {'base64': 'YR=='},
      ], _invalid),
      _call('crypto.sha256', [
        {'base64': '===='},
      ], _invalid),
      _call('crypto.sha256', ['a\ud800b'], _invalid),
      _call('crypto.sha256', ['\udc00'], _invalid),
    ],
  ),
];

/// The whole `host-services.json` document.
Map<String, Object?> hostServicesVectors() => {
  'format': vectorFormat,
  'note':
      'Generated by tools/plugin-fixtures (make plugin-fixtures); do not '
      'edit by hand. Schema: vectors/README.md.',
  'limits': hostServicesLimits,
  'world': {'pluginId': _pluginId, 'otherPluginId': _otherPluginId},
  'grantCases': _grants(),
  'storageCases': _storageCases(),
  'secureStorageCases': _secureCases(),
  'settingsCases': _settingsCases(),
  'cryptoCases': _cryptoCases(),
};
