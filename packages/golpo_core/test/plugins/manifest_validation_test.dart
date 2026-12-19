import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:golpo_bdd/plugin_package_fixture.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

Map<String, Object?> valid() => PluginPackageFixture.valid().manifestJson();

Map<String, Object?> with_(Map<String, Object?> fields) =>
    PluginPackageFixture.valid().withManifest(fields).manifestJson();

Map<String, Object?> withPermissions(Map<String, Object?> changes) {
  final permissions = {
    ...valid()['permissions']! as Map<String, Object?>,
    ...changes,
  };
  return with_({'permissions': permissions});
}

Map<String, Object?> setting(
  Object? key,
  Object? type,
  Object? defaultValue, {
  Object? label = 'A setting',
  List<Object?>? options,
}) => with_({
  'settings': [
    {
      'key': key,
      'label': label,
      'type': type,
      'default': defaultValue,
      'options': ?options,
    },
  ],
});

List<Map<String, String>> options(List<String> values) => [
  for (final v in values) {'value': v, 'label': v},
];

List<PackageError> errorsOf(Map<String, Object?> json) =>
    validateManifest(json).errors;

Matcher hasError(PackageErrorCode code, String field, {String? value}) =>
    contains(
      isA<PackageError>()
          .having((e) => e.code, 'code', code)
          .having((e) => e.field, 'field', field)
          .having(
            (e) => e.value,
            'value',
            value == null ? anything : equals(value),
          ),
    );

void main() {
  test('the fixture manifest is valid', () {
    final result = validateManifest(valid());
    expect(result.errors, isEmpty);
    expect(result.manifest, isNotNull);
  });

  test('default validators cover identity, capabilities, storage, settings, '
      'network, sign-in', () {
    expect(defaultManifestValidators.map((v) => v.runtimeType).toSet(), {
      IdentityValidator,
      CapabilityValidator,
      StoragePermissionValidator,
      SettingsSchemaValidator,
      NetworkPermissionValidator,
      SignInPermissionValidator,
    });
  });

  group('identity', () {
    final idCases = <String, bool>{
      'org.librivox.catalog': true,
      'me.nafiulis.golpo-plugin': true,
      'com.example.v2.plugin9': true,
      'a.b': true,
      'LibriVox Catalog': false,
      'org.LibriVox.catalog': false,
      'librivox': false,
      'org..catalog': false,
      '.org.catalog': false,
      'org.catalog.': false,
      'org.-catalog': false,
      'org.catalog-': false,
      'org.cat_alog': false,
      '9org.catalog': false,
      'org.librivox.catalog ': false,
      'org.librivox.cätalog': false,
      '': false,
    };
    idCases.forEach((id, ok) {
      test('id "$id" ${ok ? 'is accepted' : 'is rejected'}', () {
        final errors = errorsOf(with_({'id': id}));
        if (ok) {
          expect(errors, isEmpty);
        } else {
          expect(errors, hasError(PackageErrorCode.manifestInvalidField, 'id'));
        }
      });
    });

    String idOfLength(int n) {
      const prefix = 'org.';
      return prefix + 'a' * (n - prefix.length);
    }

    test('id length boundaries: 2 and 101 rejected, 3 and 100 accepted', () {
      expect(errorsOf(with_({'id': 'a.'})), isNotEmpty);
      expect(errorsOf(with_({'id': idOfLength(101)})), isNotEmpty);
      expect(errorsOf(with_({'id': 'a.b'})), isEmpty);
      expect(errorsOf(with_({'id': idOfLength(100)})), isEmpty);
    });

    test('name length boundaries and unicode', () {
      expect(errorsOf(with_({'name': 'n' * 40})), isEmpty);
      expect(
        errorsOf(with_({'name': 'n' * 41})),
        hasError(PackageErrorCode.manifestInvalidField, 'name'),
      );
      expect(
        errorsOf(with_({'name': ''})),
        hasError(PackageErrorCode.manifestInvalidField, 'name'),
      );
      expect(
        errorsOf(with_({'name': '   '})),
        hasError(PackageErrorCode.manifestInvalidField, 'name'),
      );
      // Counted in characters, not UTF-16 units: 40 emoji and 40 Bengali.
      expect(errorsOf(with_({'name': '\u{1F4DA}' * 40})), isEmpty);
      expect(errorsOf(with_({'name': 'গল্পের বই'})), isEmpty);
      expect(errorsOf(with_({'name': '\u{1F4DA}' * 41})), isNotEmpty);
      expect(
        errorsOf(with_({'name': 'two\nlines'})),
        hasError(PackageErrorCode.manifestInvalidField, 'name'),
      );
    });

    test('description length boundaries', () {
      expect(errorsOf(with_({'description': ''})), isEmpty);
      expect(errorsOf(with_({'description': 'd' * 300})), isEmpty);
      expect(
        errorsOf(with_({'description': 'd' * 301})),
        hasError(PackageErrorCode.manifestInvalidField, 'description'),
      );
      expect(errorsOf(with_({'description': 'one\ntwo'})), isEmpty);
      expect(errorsOf(with_({'description': 'bell\u0007'})), isNotEmpty);
    });

    test('author name must be present and not blank', () {
      expect(
        errorsOf(
          with_({
            'author': {'name': ' '},
          }),
        ),
        hasError(PackageErrorCode.manifestInvalidField, 'author.name'),
      );
      expect(
        errorsOf(
          with_({
            'author': {'name': 'x' * 101},
          }),
        ),
        hasError(PackageErrorCode.manifestInvalidField, 'author.name'),
      );
    });

    test('version and apiVersion problems are reported by parsing', () {
      expect(
        errorsOf(with_({'version': '1.2'})),
        hasError(PackageErrorCode.manifestInvalidField, 'version'),
      );
      expect(
        errorsOf(with_({'version': null})),
        hasError(PackageErrorCode.manifestMissingField, 'version'),
      );
      expect(
        errorsOf(with_({'apiVersion': '1'})),
        hasError(PackageErrorCode.manifestInvalidField, 'apiVersion'),
      );
    });

    test('a long invalid id is clipped in the error value', () {
      final errors = errorsOf(with_({'id': 'A' * 500}));
      expect(errors.single.value!.length, lessThan(100));
    });
  });

  group('capabilities', () {
    test('every known capability is accepted alone', () {
      for (final cap in PluginCapability.values) {
        final json = withPermissions({
          'secureStorage': true,
          // `account` needs a sign-in domain the network allows (task 1.18).
          if (cap == PluginCapability.account) 'signIn': ['librivox.org'],
        });
        json['capabilities'] = [cap.wireName];
        expect(errorsOf(json), isEmpty, reason: cap.wireName);
      }
    });

    test('all capabilities together are accepted', () {
      final json =
          withPermissions({
              'signIn': ['librivox.org'],
            })
            ..['capabilities'] = [
              for (final c in PluginCapability.values) c.wireName,
            ];
      expect(errorsOf(json), isEmpty);
    });

    test('unknown capability is rejected, naming it', () {
      expect(
        errorsOf(
          with_({
            'capabilities': ['filesystem'],
          }),
        ),
        hasError(
          PackageErrorCode.manifestUnknownCapability,
          'capabilities[0]',
          value: 'filesystem',
        ),
      );
    });

    test('names are case sensitive', () {
      expect(
        errorsOf(
          with_({
            'capabilities': ['Search'],
          }),
        ),
        hasError(PackageErrorCode.manifestUnknownCapability, 'capabilities[0]'),
      );
    });

    test('empty list is a missing field', () {
      expect(
        errorsOf(with_({'capabilities': <String>[]})),
        hasError(PackageErrorCode.manifestMissingField, 'capabilities'),
      );
    });

    test('validator also rejects an empty list built by hand', () {
      final manifest = PluginManifest.fromJson(valid()).manifest!;
      final empty = PluginManifest(
        id: manifest.id,
        name: manifest.name,
        version: manifest.version,
        author: manifest.author,
        description: manifest.description,
        apiVersion: manifest.apiVersion,
        capabilities: const [],
        permissions: manifest.permissions,
        bundle: manifest.bundle,
      );
      expect(
        const CapabilityValidator().validate(empty),
        hasError(PackageErrorCode.manifestMissingField, 'capabilities'),
      );
    });

    test('duplicates are rejected at the repeated entry', () {
      expect(
        errorsOf(
          with_({
            'capabilities': ['search', 'source', 'search'],
          }),
        ),
        hasError(
          PackageErrorCode.manifestInvalidField,
          'capabilities[2]',
          value: 'search',
        ),
      );
    });

    test('texts alone and texts with search are accepted', () {
      expect(
        errorsOf(
          with_({
            'capabilities': ['texts'],
          }),
        ),
        isEmpty,
      );
      expect(
        errorsOf(
          with_({
            'capabilities': ['texts', 'search'],
          }),
        ),
        isEmpty,
      );
    });

    test('non-string entries are reported', () {
      expect(
        errorsOf(
          with_({
            'capabilities': [3],
          }),
        ),
        hasError(PackageErrorCode.manifestInvalidField, 'capabilities[0]'),
      );
    });
  });

  group('texts', () {
    Future<Map<String, Object?>> fixture(String name) async {
      final lib = await Isolate.resolvePackageUri(
        Uri.parse('package:golpo_core/golpo_core.dart'),
      );
      final file = File(
        '${File.fromUri(lib!).parent.parent.path}/test/fixtures/plugins/$name/manifest.json',
      );
      return jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
    }

    test('a texts-only manifest fixture is valid', () async {
      final json = await fixture('texts-only');
      final result = validateManifest(json);
      expect(result.errors, isEmpty);
      expect(result.manifest!.capabilities, [PluginCapability.texts]);
    });

    test('a texts-plus-search manifest fixture is valid', () async {
      final json = await fixture('texts-plus-search');
      final result = validateManifest(json);
      expect(result.errors, isEmpty);
      expect(result.manifest!.capabilities, [
        PluginCapability.texts,
        PluginCapability.search,
      ]);
    });

    test('texts requires searchTexts and getTextDownload', () {
      expect(requiredEntryPoints([PluginCapability.texts]), [
        'searchTexts',
        'getTextDownload',
      ]);
    });

    test('an unknown capability next to texts is refused, naming it', () {
      expect(
        errorsOf(
          with_({
            'capabilities': ['texts', 'filesystem'],
          }),
        ),
        hasError(
          PackageErrorCode.manifestUnknownCapability,
          'capabilities[1]',
          value: 'filesystem',
        ),
      );
    });

    test('a duplicate texts entry is refused at the repeated entry', () {
      expect(
        errorsOf(
          with_({
            'capabilities': ['texts', 'texts'],
          }),
        ),
        hasError(
          PackageErrorCode.manifestInvalidField,
          'capabilities[1]',
          value: 'texts',
        ),
      );
    });
  });

  group('secure storage', () {
    final cases = <(List<String>, bool, bool)>[
      // capabilities, secureStorage, valid
      (['account'], false, false),
      (['account'], true, true),
      (['search', 'account'], false, false),
      (['search'], false, true),
      (['search'], true, true),
      (['metadata', 'progress-sync'], false, true),
    ];
    for (final (caps, storage, ok) in cases) {
      test(
        '$caps with secureStorage $storage is ${ok ? 'valid' : 'rejected'}',
        () {
          final json = withPermissions({
            'secureStorage': storage,
            if (caps.contains('account')) 'signIn': ['librivox.org'],
          })..['capabilities'] = caps;
          final errors = errorsOf(json);
          if (ok) {
            expect(errors, isEmpty);
          } else {
            expect(
              errors,
              hasError(
                PackageErrorCode.manifestInconsistentPermissions,
                'permissions.secureStorage',
              ),
            );
          }
        },
      );
    }

    test('a non-boolean secureStorage is reported by parsing', () {
      expect(
        errorsOf(withPermissions({'secureStorage': 'yes'})),
        hasError(
          PackageErrorCode.manifestInvalidField,
          'permissions.secureStorage',
        ),
      );
    });

    test('a missing secureStorage is a missing field', () {
      final permissions = {...valid()['permissions']! as Map<String, Object?>}
        ..remove('secureStorage');
      expect(
        errorsOf(with_({'permissions': permissions})),
        hasError(
          PackageErrorCode.manifestMissingField,
          'permissions.secureStorage',
        ),
      );
    });
  });

  group('settings schema', () {
    test('no settings and an empty list are valid', () {
      expect(errorsOf(valid()), isEmpty);
      expect(errorsOf(with_({'settings': <Object?>[]})), isEmpty);
    });

    final validCases = <String, Map<String, Object?>>{
      'string': setting('region', 'string', 'us'),
      'empty string default': setting('region', 'string', ''),
      'boolean true': setting('safe', 'boolean', true),
      'boolean false': setting('safe', 'boolean', false),
      'integer': setting('pages', 'integer', 10),
      'negative integer': setting('offset', 'integer', -5),
      'zero': setting('offset', 'integer', 0),
      'largest safe integer': setting('big', 'integer', 9007199254740991),
      'enum': setting(
        'region',
        'enum',
        'us',
        options: options(['us', 'uk', 'de']),
      ),
      'underscore key': setting('page_size', 'integer', 1),
      'camel case key': setting('pageSize', 'integer', 1),
      'unicode label': setting('region', 'string', '', label: 'ভাষা'),
      'label of 40': setting('region', 'string', '', label: 'l' * 40),
      'key of 40': setting('k' * 40, 'string', ''),
      'string default of 500': setting('s', 'string', 'x' * 500),
    };
    validCases.forEach((name, json) {
      test('valid: $name', () => expect(errorsOf(json), isEmpty));
    });

    final invalidCases =
        <String, (Map<String, Object?>, String, PackageErrorCode)>{
          'integer default is text': (
            setting('pages', 'integer', 'ten'),
            'settings[0].default',
            PackageErrorCode.manifestInvalidSetting,
          ),
          'integer default is a fraction': (
            setting('pages', 'integer', 1.5),
            'settings[0].default',
            PackageErrorCode.manifestInvalidSetting,
          ),
          'integer default beyond safe range': (
            setting('pages', 'integer', 9007199254740992),
            'settings[0].default',
            PackageErrorCode.manifestInvalidSetting,
          ),
          'boolean default is text': (
            setting('safe', 'boolean', 'true'),
            'settings[0].default',
            PackageErrorCode.manifestInvalidSetting,
          ),
          'string default is a number': (
            setting('region', 'string', 3),
            'settings[0].default',
            PackageErrorCode.manifestInvalidSetting,
          ),
          'string default too long': (
            setting('region', 'string', 'x' * 501),
            'settings[0].default',
            PackageErrorCode.manifestInvalidSetting,
          ),
          'enum default not among options': (
            setting('region', 'enum', 'fr', options: options(['us', 'uk'])),
            'settings[0].default',
            PackageErrorCode.manifestInvalidSetting,
          ),
          'enum without options': (
            setting('region', 'enum', 'us', options: <Object?>[]),
            'settings[0].options',
            PackageErrorCode.manifestInvalidSetting,
          ),
          'enum with duplicate option values': (
            setting('region', 'enum', 'us', options: options(['us', 'us'])),
            'settings[0].options[1].value',
            PackageErrorCode.manifestInvalidSetting,
          ),
          'enum with empty option value': (
            setting('region', 'enum', '', options: options([''])),
            'settings[0].options[0].value',
            PackageErrorCode.manifestInvalidSetting,
          ),
          'enum with too many options': (
            setting(
              'region',
              'enum',
              'o0',
              options: options([for (var i = 0; i < 51; i++) 'o$i']),
            ),
            'settings[0].options',
            PackageErrorCode.manifestInvalidSetting,
          ),
          'enum option label too long': (
            setting(
              'region',
              'enum',
              'us',
              options: [
                {'value': 'us', 'label': 'l' * 41},
              ],
            ),
            'settings[0].options[0].label',
            PackageErrorCode.manifestInvalidSetting,
          ),
          'key starts with a digit': (
            setting('1page', 'integer', 1),
            'settings[0].key',
            PackageErrorCode.manifestInvalidSetting,
          ),
          'key has a space': (
            setting('page size', 'integer', 1),
            'settings[0].key',
            PackageErrorCode.manifestInvalidSetting,
          ),
          'key is empty': (
            setting('', 'integer', 1),
            'settings[0].key',
            PackageErrorCode.manifestInvalidSetting,
          ),
          'key too long': (
            setting('k' * 41, 'integer', 1),
            'settings[0].key',
            PackageErrorCode.manifestInvalidSetting,
          ),
          'label too long': (
            setting('pages', 'integer', 1, label: 'l' * 41),
            'settings[0].label',
            PackageErrorCode.manifestInvalidSetting,
          ),
          'label blank': (
            setting('pages', 'integer', 1, label: '  '),
            'settings[0].label',
            PackageErrorCode.manifestInvalidSetting,
          ),
          'password type': (
            setting('secret', 'password', ''),
            'settings[0].type',
            PackageErrorCode.manifestInvalidSetting,
          ),
          'unknown type': (
            setting('pages', 'float', 1),
            'settings[0].type',
            PackageErrorCode.manifestInvalidSetting,
          ),
          'missing default': (
            with_({
              'settings': [
                {'key': 'pages', 'label': 'Pages', 'type': 'integer'},
              ],
            }),
            'settings[0].default',
            PackageErrorCode.manifestMissingField,
          ),
        };
    invalidCases.forEach((name, c) {
      final (json, field, code) = c;
      test('invalid: $name', () {
        expect(errorsOf(json), hasError(code, field));
      });
    });

    test('the setting key is named in default errors', () {
      expect(
        errorsOf(setting('pages', 'integer', 'ten')),
        hasError(
          PackageErrorCode.manifestInvalidSetting,
          'settings[0].default',
          value: 'pages',
        ),
      );
    });

    test('password rejection explains that credentials use sign-in', () {
      final error = errorsOf(setting('secret', 'password', '')).single;
      expect(error.detail, contains('credentials must use sign-in'));
    });

    test('duplicate keys are rejected at the second occurrence', () {
      final json = with_({
        'settings': [
          {'key': 'pages', 'label': 'A', 'type': 'integer', 'default': 1},
          {'key': 'pages', 'label': 'B', 'type': 'integer', 'default': 2},
        ],
      });
      final errors = errorsOf(json);
      expect(
        errors,
        hasError(
          PackageErrorCode.manifestInvalidSetting,
          'settings[1].key',
          value: 'pages',
        ),
      );
      expect(errors, hasLength(1));
    });

    test('keys differing only by case are distinct', () {
      final json = with_({
        'settings': [
          {'key': 'pages', 'label': 'A', 'type': 'integer', 'default': 1},
          {'key': 'Pages', 'label': 'B', 'type': 'integer', 'default': 2},
        ],
      });
      expect(errorsOf(json), isEmpty);
    });

    test('30 settings are accepted and 31 rejected', () {
      List<Object?> many(int n) => [
        for (var i = 0; i < n; i++)
          {'key': 'k$i', 'label': 'K', 'type': 'boolean', 'default': true},
      ];
      expect(errorsOf(with_({'settings': many(30)})), isEmpty);
      expect(
        errorsOf(with_({'settings': many(31)})),
        hasError(PackageErrorCode.manifestInvalidSetting, 'settings'),
      );
    });

    test('every bad setting is reported, not only the first', () {
      final json = with_({
        'settings': [
          {'key': 'a', 'label': 'A', 'type': 'integer', 'default': 'x'},
          {'key': 'b', 'label': 'B', 'type': 'boolean', 'default': 'y'},
          {'key': 'a', 'label': 'C', 'type': 'string', 'default': ''},
        ],
      });
      final fields = errorsOf(json).map((e) => e.field).toList();
      expect(
        fields,
        containsAll([
          'settings[0].default',
          'settings[1].default',
          'settings[2].key',
        ]),
      );
    });
  });

  group('all errors in one pass', () {
    test('semantic faults from every validator are reported together', () {
      final json = with_({
        'id': 'Not An Id',
        'name': 'n' * 50,
        'description': 'd' * 400,
        'capabilities': ['account', 'account'],
        'permissions': {'network': <String>[], 'secureStorage': false},
        'settings': [
          {'key': 'a b', 'label': 'A', 'type': 'integer', 'default': 'x'},
          {
            'key': 'e',
            'label': 'E',
            'type': 'enum',
            'default': 'z',
            'options': options(['x']),
          },
        ],
      });
      final errors = errorsOf(json);
      expect(errors, hasError(PackageErrorCode.manifestInvalidField, 'id'));
      expect(errors, hasError(PackageErrorCode.manifestInvalidField, 'name'));
      expect(
        errors,
        hasError(PackageErrorCode.manifestInvalidField, 'description'),
      );
      expect(
        errors,
        hasError(PackageErrorCode.manifestInvalidField, 'capabilities[1]'),
      );
      expect(
        errors,
        hasError(
          PackageErrorCode.manifestInconsistentPermissions,
          'permissions.secureStorage',
        ),
      );
      expect(
        errors,
        hasError(PackageErrorCode.manifestInvalidSetting, 'settings[0].key'),
      );
      expect(
        errors,
        hasError(
          PackageErrorCode.manifestInvalidSetting,
          'settings[0].default',
        ),
      );
      expect(
        errors,
        hasError(
          PackageErrorCode.manifestInvalidSetting,
          'settings[1].default',
        ),
      );
      expect(
        errors,
        hasError(
          PackageErrorCode.manifestInconsistentPermissions,
          'permissions.signIn',
        ),
      );
      expect(errors, hasLength(9));
    });

    test('an invalid id and a missing version are reported together', () {
      final errors = errorsOf(
        with_({'id': 'LibriVox Catalog', 'version': null}),
      );
      expect(errors, hasError(PackageErrorCode.manifestInvalidField, 'id'));
      expect(
        errors,
        hasError(PackageErrorCode.manifestMissingField, 'version'),
      );
      expect(errors, hasLength(2));
    });

    test('structural errors are not duplicated by the identity fallback', () {
      final errors = errorsOf(with_({'id': 3, 'version': null}));
      expect(errors.where((e) => e.field == 'id'), hasLength(1));
    });

    test('a validator list can be replaced or extended', () {
      final result = validateManifest(
        with_({'id': 'Bad Id'}),
        validators: const [],
      );
      expect(result.errors, isEmpty);
    });

    test('invalid json never throws', () {
      expect(errorsOf({}), isNotEmpty);
      expect(
        errorsOf({'id': null, 'author': 5, 'capabilities': 'search'}),
        isNotEmpty,
      );
    });
  });
}
