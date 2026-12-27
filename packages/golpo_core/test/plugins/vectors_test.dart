/// Runs the language-neutral manifest and allowlist vectors
/// (`tools/plugin-fixtures/vectors/manifest.json` and `allowlist.json`, task
/// PLG-120) through the real strict reader, validators and domain matcher.
///
/// The vectors are the contract shared with the plugin SDK: a disagreement
/// is a spec change, not a test to adjust (see the README next to the
/// vectors). The package vectors run in `golpo_plugin_host`.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

Directory _vectorsDir() {
  var dir = Directory.current.absolute;
  while (true) {
    final candidate = Directory('${dir.path}/tools/plugin-fixtures/vectors');
    if (candidate.existsSync()) return candidate;
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError('tools/plugin-fixtures/vectors not found');
    }
    dir = parent;
  }
}

/// The manifest API version a case is judged for, when it names one.
ApiVersion? _apiVersion(Map<String, Object?> c) => switch (c['apiVersion']) {
  final String text => ApiVersion.tryParse(text),
  _ => null,
};

Map<String, Object?> _load(String name) =>
    jsonDecode(File('${_vectorsDir().path}/$name').readAsStringSync())!
        as Map<String, Object?>;

/// The bytes a content object describes (vectors README, "Content objects").
Uint8List _contentBytes(Map<String, Object?> c) {
  expect(
    c.keys.toSet().difference({'text', 'base64', 'json', 'padTo', 'padByte'}),
    isEmpty,
    reason: 'unknown member in a content object',
  );
  final sources = ['text', 'base64', 'json'].where(c.containsKey).toList();
  expect(sources, hasLength(1), reason: 'exactly one of text, base64, json');
  final List<int> base = switch (sources.single) {
    'text' => utf8.encode(c['text']! as String),
    'base64' => base64Decode(c['base64']! as String),
    _ => utf8.encode(jsonEncode(c['json'])),
  };
  final padTo = c['padTo'] as int?;
  if (padTo == null) return Uint8List.fromList(base);
  expect(padTo, greaterThanOrEqualTo(base.length), reason: 'padTo too small');
  return Uint8List.fromList([
    ...base,
    ...List<int>.filled(padTo - base.length, (c['padByte'] as int?) ?? 0x20),
  ]);
}

/// The install pipeline's manifest path: strict bytes, then validation.
List<PackageError> _validate(List<int> bytes) {
  final Object? json;
  try {
    json = decodeStrictJson(bytes);
  } on StrictJsonException catch (e) {
    return [e.error];
  }
  if (json is! Map<String, Object?>) {
    return [const PackageError(PackageErrorCode.manifestMalformed)];
  }
  return validateManifest(json).errors;
}

Set<(String, String?)> _errorSet(Iterable<PackageError> errors) => {
  for (final e in errors) (e.code.code, e.field),
};

String _kebab(String camel) =>
    camel.replaceAllMapped(RegExp('[A-Z]'), (m) => '-${m[0]!.toLowerCase()}');

void _requireKeys(
  Map<String, Object?> map,
  Set<String> required,
  Set<String> optional,
  String where,
) {
  expect(
    map.keys.toSet().difference({...required, ...optional}),
    isEmpty,
    reason: '$where has unknown members',
  );
  expect(
    required.difference(map.keys.toSet()),
    isEmpty,
    reason: '$where lacks members',
  );
}

List<Map<String, Object?>> _cases(Map<String, Object?> file, String key) =>
    (file[key]! as List<Object?>).cast<Map<String, Object?>>();

void main() {
  final manifest = _load('manifest.json');
  final allowlist = _load('allowlist.json');

  group('headers match the host', () {
    test('manifest.json assumes the host API version and limits', () {
      expect(manifest['format'], 1);
      // The header names the API the SDK's types describe (1.0 until the
      // 1.1 types ship, task 1.6 of add-librivox-debrid); the host must
      // support at least that.
      final header = ApiVersion.tryParse(
        manifest['hostApiVersion']! as String,
      )!;
      expect(checkApiCompatibility(header), isA<ApiCompatible>());
      expect(manifest['limits'], {
        'manifestMaxBytes': maxManifestBytes,
        'manifestMaxDepth': maxManifestDepth,
        'idMinLength': ManifestLimits.idMinLength,
        'idMaxLength': ManifestLimits.idMaxLength,
        'nameMaxLength': ManifestLimits.nameMaxLength,
        'descriptionMaxLength': ManifestLimits.descriptionMaxLength,
        'authorNameMaxLength': ManifestLimits.authorNameMaxLength,
        'settingLabelMaxLength': ManifestLimits.settingLabelMaxLength,
        'settingKeyMaxLength': ManifestLimits.settingKeyMaxLength,
        'maxSettings': ManifestLimits.maxSettings,
        'maxOptions': ManifestLimits.maxOptions,
        'optionValueMaxLength': ManifestLimits.optionValueMaxLength,
        'stringDefaultMaxLength': ManifestLimits.stringDefaultMaxLength,
        'maxNetworkPatterns': DomainAllowlist.maxPatterns,
        'maxSignInDomains': DomainAllowlist.maxPatterns,
        'maxSafeInteger': ManifestLimits.maxSafeInteger,
      });
    });

    test('allowlist.json assumes the host pattern limit', () {
      expect(allowlist['format'], 1);
      expect(allowlist['limits'], {'maxPatterns': DomainAllowlist.maxPatterns});
    });
  });

  group('manifest vectors', () {
    final cases = _cases(manifest, 'cases');

    test('every case is well formed and names are unique', () {
      final names = <String>{};
      for (final c in cases) {
        _requireKeys(
          c,
          {'name', 'description', 'inputEncoding', 'input', 'expected'},
          {},
          'case ${c['name']}',
        );
        expect(names.add(c['name']! as String), isTrue, reason: '${c['name']}');
        expect(c['inputEncoding'], isIn(['json', 'bytes']));
        final expected = c['expected']! as Map<String, Object?>;
        if (expected['ok'] == true) {
          _requireKeys(expected, {'ok'}, {'normalized'}, '${c['name']}');
        } else {
          _requireKeys(
            expected,
            {'ok', 'code', 'errors'},
            {'field'},
            '${c['name']}',
          );
          final errors = _cases(expected, 'errors');
          expect(errors, isNotEmpty);
          expect(errors.first['code'], expected['code']);
          expect(errors.first['field'], expected['field']);
          for (final e in errors) {
            expect(PackageErrorCode.fromCode(e['code']! as String), isNotNull);
          }
        }
      }
    });

    for (final c in cases) {
      test('${c['name']}: ${c['description']}', () {
        final input = c['input'];
        final bytes = c['inputEncoding'] == 'json'
            ? utf8.encode(jsonEncode(input))
            : _contentBytes((input! as Map).cast<String, Object?>());
        final errors = _validate(bytes);
        final expected = c['expected']! as Map<String, Object?>;
        if (expected['ok'] == true) {
          expect(errors, isEmpty, reason: errors.join('; '));
          final normalized = expected['normalized'] as Map<String, Object?>?;
          if (normalized != null) {
            final parsed = parseManifestJson(
              decodeStrictJson(bytes)! as Map<String, Object?>,
            ).manifest!;
            if (normalized.containsKey('network')) {
              expect(
                DomainAllowlist.fromManifest(parsed).patterns,
                normalized['network'],
              );
            }
            if (normalized.containsKey('signIn')) {
              expect(parsed.permissions.signInDomains, normalized['signIn']);
            }
          }
        } else {
          final wanted = {
            for (final e in _cases(expected, 'errors'))
              (e['code']! as String, e['field'] as String?),
          };
          expect(_errorSet(errors), wanted, reason: errors.join('; '));
          expect(errors.first.code.code, expected['code']);
          expect(errors.first.field, expected['field']);
        }
      });
    }

    test('every manifest.* error code appears in a manifest vector', () {
      final seen = <String>{};
      for (final c in cases) {
        final expected = c['expected']! as Map<String, Object?>;
        if (expected['ok'] == false) {
          seen.addAll(
            _cases(expected, 'errors').map((e) => e['code']! as String),
          );
        }
      }
      final missing = [
        for (final code in PackageErrorCode.values)
          if (code.code.startsWith('manifest.') && !seen.contains(code.code))
            code.code,
      ];
      expect(missing, isEmpty, reason: 'no manifest vector raises $missing');
    });
  });

  group('API compatibility vectors', () {
    final cases = _cases(manifest, 'apiCompatibility');

    for (final c in cases) {
      test('${c['name']}: ${c['description']}', () {
        _requireKeys(
          c,
          {'name', 'description', 'host', 'declared', 'expected'},
          {},
          '${c['name']}',
        );
        final host = ApiVersion.tryParse(c['host']! as String)!;
        final declared = ApiVersion.tryParse(c['declared']! as String)!;
        final result = checkApiCompatibility(
          declared,
          host: HostApiSupport(major: host.major, minor: host.minor),
        );
        final expected = c['expected']! as Map<String, Object?>;
        if (expected['ok'] == true) {
          expect(result, isA<ApiCompatible>());
        } else {
          expect(result, isA<ApiIncompatible>());
          expect((result as ApiIncompatible).error.code.code, expected['code']);
        }
      });
    }

    test('both package.api-* codes are covered', () {
      final codes = {
        for (final c in cases)
          if ((c['expected']! as Map)['ok'] == false)
            (c['expected']! as Map)['code'],
      };
      expect(codes, {'package.api-too-new', 'package.api-unsupported'});
    });
  });

  group('allowlist pattern vectors', () {
    final cases = _cases(allowlist, 'patternCases');
    test('there are cases, with unique names', () {
      expect(cases, isNotEmpty);
      expect({for (final c in cases) c['name']}, hasLength(cases.length));
    });

    for (final c in cases) {
      test('${c['name']}: ${c['description']}', () {
        _requireKeys(
          c,
          {'name', 'description', 'pattern', 'expected'},
          {},
          '${c['name']}',
        );
        final pattern = c['pattern']! as String;
        final expected = c['expected']! as Map<String, Object?>;
        final errors = DomainAllowlist.validate([pattern]);
        if (expected['ok'] == true) {
          _requireKeys(expected, {'ok', 'canonical', 'wildcard'}, {}, 'x');
          final parsed = DomainPattern.parse(pattern);
          expect('$parsed', expected['canonical']);
          expect(parsed.isWildcard, expected['wildcard']);
          expect(errors, isEmpty);
          // The canonical form is a fixed point.
          expect('${DomainPattern.parse('$parsed')}', expected['canonical']);
        } else {
          _requireKeys(expected, {'ok', 'code', 'problem'}, {}, 'x');
          expect(expected['code'], 'manifest.invalid-permission');
          final thrown = throwsA(
            isA<DomainPatternException>().having(
              (e) => _kebab(e.problem.name),
              'problem',
              expected['problem'],
            ),
          );
          expect(() => DomainPattern.parse(pattern), thrown);
          expect(_errorSet(errors), {
            ('manifest.invalid-permission', 'permissions.network[0]'),
          });
        }
      });
    }
  });

  group('allowlist list vectors', () {
    for (final c in _cases(allowlist, 'listCases')) {
      test('${c['name']}: ${c['description']}', () {
        _requireKeys(
          c,
          {'name', 'description', 'patterns', 'expected'},
          {'apiVersion'},
          '${c['name']}',
        );
        final patterns = (c['patterns']! as List<Object?>).cast<String>();
        final expected = c['expected']! as Map<String, Object?>;
        final apiVersion = _apiVersion(c);
        final errors = DomainAllowlist.validate(
          patterns,
          apiVersion: apiVersion,
        );
        if (expected['ok'] == true) {
          expect(errors, isEmpty, reason: errors.join('; '));
          expect(
            DomainAllowlist.parse(
              patterns,
              allowAnyHost: apiVersion != null,
            ).patterns,
            expected['canonical'],
          );
        } else {
          final wanted = _cases(expected, 'errors');
          expect(_errorSet(errors), {
            for (final e in wanted)
              (e['code']! as String, e['field'] as String?),
          });
          for (final (i, e) in wanted.indexed) {
            final problem = e['problem']! as String;
            final detail = errors[i].detail;
            if (problem == 'too-many') {
              expect(detail, contains('at most'));
            } else {
              final p = DomainPatternProblem.values.singleWhere(
                (v) => _kebab(v.name) == problem,
              );
              expect(detail, contains(p.description));
            }
          }
        }
      });
    }
  });

  group('allowlist match vectors', () {
    final cases = _cases(allowlist, 'matchCases');
    test('there are cases, with unique names', () {
      expect(cases, isNotEmpty);
      expect({for (final c in cases) c['name']}.length, cases.length);
    });

    for (final c in cases) {
      final kind = c.containsKey('host') ? 'host' : 'url';
      test('${c['name']}: ${c['description']}', () {
        _requireKeys(
          c,
          {'name', 'description', 'patterns', kind, 'expected'},
          {'apiVersion'},
          '${c['name']}',
        );
        final list = DomainAllowlist.parse(
          (c['patterns']! as List<Object?>).cast<String>(),
          allowAnyHost: _apiVersion(c) != null,
        );
        final expected = (c['expected']! as Map<String, Object?>)['allowed'];
        final actual = kind == 'host'
            ? list.allowsHost(c['host']! as String)
            : list.allowsUrl(c['url']! as String);
        expect(actual, expected);
      });
    }
  });
}
