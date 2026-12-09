import 'dart:convert';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

Map<String, Object?> validJson() => {
  'id': 'org.librivox.catalog',
  'name': 'LibriVox',
  'version': '1.2.0',
  'author': {'name': 'LibriVox', 'url': 'https://librivox.org'},
  'description': 'Public domain audiobooks.',
  'apiVersion': '1.0',
  'capabilities': ['search', 'source', 'account', 'texts'],
  'permissions': {
    'network': ['librivox.org', '*.archive.org'],
    'signIn': ['login.librivox.org'],
    'secureStorage': true,
  },
  'settings': [
    {
      'key': 'region',
      'label': 'Region',
      'type': 'enum',
      'default': 'us',
      'options': [
        {'value': 'us', 'label': 'United States'},
        {'value': 'uk', 'label': 'United Kingdom'},
      ],
    },
    {'key': 'limit', 'label': 'Limit', 'type': 'integer', 'default': 10},
  ],
  'bundle': {'file': 'plugin.js', 'sha256': 'a' * 64},
  'icon': {'file': 'icon.png', 'sha256': 'b' * 64},
  'keyId': 'first-party-1',
};

PluginManifest parseOk(Map<String, Object?> json) {
  final result = PluginManifest.fromJson(json);
  expect(result.errors, isEmpty);
  return result.manifest!;
}

List<PackageError> parseErrors(Map<String, Object?> json) {
  final result = PluginManifest.fromJson(json);
  expect(result.manifest, isNull);
  return result.errors;
}

Map<String, Object?> without(String key) => validJson()..remove(key);

Matcher error(PackageErrorCode code, String? field) => isA<PackageError>()
    .having((e) => e.code, 'code', code)
    .having((e) => e.field, 'field', field);

void main() {
  group('parsing a valid manifest', () {
    test('reads every field', () {
      final m = parseOk(validJson());
      expect(m.id, 'org.librivox.catalog');
      expect(m.version, const SemanticVersion(1, 2, 0));
      expect(m.apiVersion, const ApiVersion(1, 0));
      expect(m.author.url, 'https://librivox.org');
      expect(m.capabilities, [
        PluginCapability.search,
        PluginCapability.source,
        PluginCapability.account,
        PluginCapability.texts,
      ]);
      expect(m.permissions.network, ['librivox.org', '*.archive.org']);
      expect(m.permissions.signIn, ['login.librivox.org']);
      expect(m.permissions.secureStorage, isTrue);
      expect(m.settings.first.type, SettingType.enumeration);
      expect(m.settings.first.options.map((o) => o.value), ['us', 'uk']);
      expect(m.settings.last.defaultValue, 10);
      expect(m.bundle.file, 'plugin.js');
      expect(m.icon!.file, 'icon.png');
      expect(m.keyId, 'first-party-1');
    });

    test('accepts a minimal manifest', () {
      final json = validJson()
        ..remove('settings')
        ..remove('icon')
        ..remove('keyId');
      (json['permissions']! as Map<String, Object?>).remove('signIn');
      json['capabilities'] = ['progress-sync'];
      final m = parseOk(json);
      expect(m.settings, isEmpty);
      expect(m.icon, isNull);
      expect(m.permissions.signIn, isNull);
      expect(m.capabilities, [PluginCapability.progressSync]);
    });

    test('parseManifest decodes text', () {
      final result = parseManifest(jsonEncode(validJson()));
      expect(result, isA<ManifestParsed>());
      expect(result.manifest, parseOk(validJson()));
    });

    test('round trips through toJson and text', () {
      final m = parseOk(validJson());
      expect(m.toJson(), validJson());
      expect(parseOk(m.toJson()), m);
      expect(parseManifest(jsonEncode(m.toJson())).manifest, m);
    });

    test('preserves unknown fields and compares them', () {
      final json = validJson()
        ..['x-future'] = {
          'a': [1, 2],
        };
      final m = parseOk(json);
      expect(m.unknownFields, {
        'x-future': {
          'a': [1, 2],
        },
      });
      expect(m.toJson()['x-future'], {
        'a': [1, 2],
      });
      expect(parseOk(m.toJson()), m);
      expect(m, isNot(parseOk(validJson())));
    });
  });

  group('structural errors', () {
    test('input that is not JSON', () {
      final result = parseManifest('{nope');
      expect(result, isA<ManifestRejected>());
      expect(result.errors.single.code, PackageErrorCode.manifestMalformed);
    });

    test('input that is not an object', () {
      for (final text in ['[]', '"x"', '3', 'null']) {
        expect(
          parseManifest(text).errors.single.code,
          PackageErrorCode.manifestMalformed,
          reason: text,
        );
      }
    });

    test('missing required fields name their path', () {
      for (final key in [
        'id',
        'name',
        'version',
        'author',
        'description',
        'apiVersion',
        'capabilities',
        'permissions',
        'bundle',
      ]) {
        expect(
          parseErrors(without(key)).single,
          error(PackageErrorCode.manifestMissingField, key),
          reason: key,
        );
      }
    });

    test('missing nested fields', () {
      final json = validJson();
      (json['permissions']! as Map<String, Object?>).remove('secureStorage');
      (json['bundle']! as Map<String, Object?>).remove('sha256');
      expect(parseErrors(json), [
        error(
          PackageErrorCode.manifestMissingField,
          'permissions.secureStorage',
        ),
        error(PackageErrorCode.manifestMissingField, 'bundle.sha256'),
      ]);
    });

    test('empty capability list is a missing field', () {
      final json = validJson()..['capabilities'] = <Object?>[];
      expect(
        parseErrors(json).single,
        error(PackageErrorCode.manifestMissingField, 'capabilities'),
      );
    });

    test('wrong types are invalid fields', () {
      final cases = <String, Object?>{
        'id': 3,
        'name': ['x'],
        'description': true,
        'author': 'someone',
        'capabilities': 'search',
        'permissions': [],
        'bundle': 'plugin.js',
      };
      cases.forEach((key, value) {
        final json = validJson()..[key] = value;
        expect(
          parseErrors(json).single,
          error(PackageErrorCode.manifestInvalidField, key),
          reason: key,
        );
      });
    });

    test('wrong nested types carry the full path', () {
      final json = validJson();
      (json['permissions']! as Map<String, Object?>)
        ..['network'] = ['ok.example', 4]
        ..['secureStorage'] = 'yes';
      expect(parseErrors(json), [
        error(PackageErrorCode.manifestInvalidField, 'permissions.network[1]'),
        error(
          PackageErrorCode.manifestInvalidField,
          'permissions.secureStorage',
        ),
      ]);
    });

    test('bad version strings', () {
      for (final bad in ['1.2', 'v1.2.3', '01.2.3', '1.2.3.4', '']) {
        final json = validJson()..['version'] = bad;
        expect(
          parseErrors(json).single,
          error(PackageErrorCode.manifestInvalidField, 'version'),
          reason: bad,
        );
      }
      for (final bad in ['1', '1.0.0', 'one.two', '1.-1']) {
        final json = validJson()..['apiVersion'] = bad;
        expect(
          parseErrors(json).single,
          error(PackageErrorCode.manifestInvalidField, 'apiVersion'),
          reason: bad,
        );
      }
    });

    test('unknown capability names the value', () {
      final json = validJson()..['capabilities'] = ['search', 'filesystem'];
      final e = parseErrors(json).single;
      expect(
        e,
        error(PackageErrorCode.manifestUnknownCapability, 'capabilities[1]'),
      );
      expect(e.value, 'filesystem');
      expect(e.message, contains('filesystem'));
    });

    test('settings: unknown or password type, missing default or options', () {
      final json = validJson()
        ..['settings'] = [
          {'key': 'p', 'label': 'P', 'type': 'password', 'default': ''},
          {'key': 'n', 'label': 'N', 'type': 'integer'},
          {'key': 'e', 'label': 'E', 'type': 'enum', 'default': 'a'},
          'nope',
        ];
      expect(parseErrors(json), [
        error(PackageErrorCode.manifestInvalidSetting, 'settings[0].type'),
        error(PackageErrorCode.manifestMissingField, 'settings[1].default'),
        error(PackageErrorCode.manifestMissingField, 'settings[2].options'),
        error(PackageErrorCode.manifestInvalidField, 'settings[3]'),
      ]);
    });

    test('collects several errors in one pass', () {
      final json = validJson()
        ..['id'] = 7
        ..['version'] = 'x'
        ..['capabilities'] = ['nope']
        ..remove('description');
      final fields = parseErrors(json).map((e) => e.field).toSet();
      expect(fields, {'id', 'version', 'capabilities[0]', 'description'});
    });

    test('null counts as missing', () {
      final json = validJson()..['name'] = null;
      expect(
        parseErrors(json).single,
        error(PackageErrorCode.manifestMissingField, 'name'),
      );
    });
  });

  group('validator seam', () {
    test('validators run after a successful parse and their errors win', () {
      final result = parseManifest(
        jsonEncode(validJson()),
        validators: [_Reject()],
      );
      expect(result, isA<ManifestRejected>());
      expect(result.errors.single.code, PackageErrorCode.manifestInvalidField);
    });

    test('validators do not run when parsing failed', () {
      final result = parseManifest('{}', validators: [_Reject()]);
      expect(
        result.errors.map((e) => e.code),
        isNot(contains(PackageErrorCode.manifestInvalidField)),
      );
    });
  });

  group('equality', () {
    test('equal manifests are equal and hash alike', () {
      final a = parseOk(validJson());
      final b = parseOk(validJson());
      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });

    test('any field change breaks equality', () {
      final base = parseOk(validJson());
      final changes = <String, Object?>{
        'id': 'org.other.catalog',
        'version': '1.2.1',
        'apiVersion': '1.1',
        'capabilities': ['search'],
        'keyId': 'other',
        'bundle': {'file': 'plugin.js', 'sha256': 'c' * 64},
      };
      changes.forEach((key, value) {
        expect(parseOk(validJson()..[key] = value), isNot(base), reason: key);
      });
    });

    test('lists are unmodifiable', () {
      final m = parseOk(validJson());
      expect(
        () => m.capabilities.add(PluginCapability.search),
        throwsUnsupportedError,
      );
    });
  });

  group('versions', () {
    test('semantic version ordering', () {
      SemanticVersion v(String s) => SemanticVersion.tryParse(s)!;
      expect(v('1.2.3') < v('1.10.0'), isTrue);
      expect(v('1.0.0-alpha') < v('1.0.0'), isTrue);
      expect(v('1.0.0-alpha') < v('1.0.0-alpha.1'), isTrue);
      expect(v('1.0.0-alpha.2') < v('1.0.0-alpha.10'), isTrue);
      expect(v('1.0.0-1') < v('1.0.0-alpha'), isTrue);
      expect(v('1.0.0+a').compareTo(v('1.0.0+b')), 0);
      expect(v('2.0.0') >= v('1.9.9'), isTrue);
      expect(v('1.0.0-rc.1+b5').toString(), '1.0.0-rc.1+b5');
    });

    test('api version ordering and parsing', () {
      expect(ApiVersion.tryParse('1.3')! > ApiVersion.tryParse('1.1')!, isTrue);
      expect(ApiVersion.tryParse('2.0')! > ApiVersion.tryParse('1.9')!, isTrue);
      expect(ApiVersion.tryParse('1.0'), const ApiVersion(1, 0));
      expect(ApiVersion.tryParse('1'), isNull);
      expect(const ApiVersion(1, 2).toString(), '1.2');
    });
  });

  group('package errors', () {
    test('codes are unique, well formed and round trip', () {
      final names = PackageErrorCode.values.map((c) => c.code).toList();
      expect(names.toSet().length, names.length);
      for (final c in PackageErrorCode.values) {
        expect(
          c.code,
          matches(RegExp(r'^(manifest|package)\.[a-z]+(-[a-z]+)*$')),
        );
        expect(PackageErrorCode.fromCode(c.code), c);
      }
      expect(PackageErrorCode.fromCode('nope'), isNull);
    });

    test('golden code list: renaming a code must fail this test', () {
      expect(PackageErrorCode.values.map((c) => c.code).toList(), [
        'manifest.malformed',
        'manifest.invalid-encoding',
        'manifest.duplicate-key',
        'manifest.missing-field',
        'manifest.invalid-field',
        'manifest.unknown-capability',
        'manifest.invalid-permission',
        'manifest.inconsistent-permissions',
        'manifest.invalid-setting',
        'package.unexpected-entry',
        'package.unsafe-path',
        'package.too-large',
        'package.unreadable',
        'package.hash-mismatch',
        'package.hash-missing',
        'package.bad-signature',
        'package.signature-unavailable',
        'package.api-too-new',
        'package.api-unsupported',
        'package.bundle-other-host',
        'package.bundle-path-invalid',
        'package.bundle-missing',
        'package.unpacked-disabled',
      ]);
    });

    test('messages are plain language without technical text', () {
      for (final c in PackageErrorCode.values) {
        final e = PackageError(
          c,
          field: 'x.y',
          detail: 'FormatException at #0 package:foo/bar.dart',
        );
        expect(e.message, isNotEmpty);
        expect(e.message, isNot(contains('Exception')));
        expect(e.message, isNot(contains('#0')));
        expect(e.message, isNot(contains('package:')));
        expect(e.message, contains('x.y'));
      }
    });

    test('bad signature explains the plugin is untrusted', () {
      final message = const PackageError(PackageErrorCode.packageBadSignature)
          .message
          .toLowerCase();
      expect(message, contains('could not be verified'));
      expect(message, contains('should not be trusted'));
    });

    test('value equality', () {
      const a = PackageError(
        PackageErrorCode.manifestMissingField,
        field: 'id',
      );
      const b = PackageError(
        PackageErrorCode.manifestMissingField,
        field: 'id',
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a.codeName, 'manifest.missing-field');
    });
  });
}

class _Reject implements ManifestValidator {
  @override
  List<PackageError> validate(PluginManifest manifest) => const [
    PackageError(PackageErrorCode.manifestInvalidField, field: 'id'),
  ];
}
