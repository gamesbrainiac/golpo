/// Runs the language-neutral package vectors
/// (`tools/plugin-fixtures/vectors/package.json`, task PLG-120) through the
/// real install pipeline (`ArchiveReader`, then `PackageVerifier`), checks
/// that the committed vector files are what the generator writes, and
/// asserts that every error code is covered by a vector or explicitly
/// excepted.
///
/// The vectors are the contract shared with the plugin SDK: a disagreement is
/// a spec change, not a test to adjust (see the README next to the vectors).
/// The manifest and allowlist vectors run in `golpo_core`, the fetch-safety
/// vectors in `test/security/network_policy_test.dart`.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/vectors.dart';
import 'package:test/test.dart';

import '../support/fixture_set.dart';
import '../support/package_archive.dart';
import '../support/zip_builder.dart';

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

Map<String, Object?> _load(String name) =>
    jsonDecode(File('${_vectorsDir().path}/$name').readAsStringSync())!
        as Map<String, Object?>;

/// Content objects, as in the vectors README. `$sha256(<entry>)` in a JSON
/// string stands for the hex SHA-256 of that entry's content.
Uint8List _contentBytes(
  Map<String, Object?> c,
  String Function(String entry) sha256Of,
) {
  expect(
    c.keys.toSet().difference({'text', 'base64', 'json', 'padTo', 'padByte'}),
    isEmpty,
    reason: 'unknown member in a content object',
  );
  final sources = ['text', 'base64', 'json'].where(c.containsKey).toList();
  expect(sources, hasLength(1), reason: 'exactly one of text, base64, json');
  Object? substitute(Object? v) {
    if (v is String) {
      final m = RegExp(r'^\$sha256\((.+)\)$').firstMatch(v);
      return m == null ? v : sha256Of(m[1]!);
    }
    if (v is List) return [for (final e in v) substitute(e)];
    if (v is Map) {
      return {for (final e in v.entries) e.key: substitute(e.value)};
    }
    return v;
  }

  final List<int> base = switch (sources.single) {
    'text' => utf8.encode(c['text']! as String),
    'base64' => base64Decode(c['base64']! as String),
    _ => utf8.encode(jsonEncode(substitute(c['json']))),
  };
  final padTo = c['padTo'] as int?;
  if (padTo == null) return Uint8List.fromList(base);
  expect(padTo, greaterThanOrEqualTo(base.length), reason: 'padTo too small');
  return Uint8List.fromList([
    ...base,
    ...List<int>.filled(padTo - base.length, (c['padByte'] as int?) ?? 0x20),
  ]);
}

/// The archive an `entries` description stands for.
Uint8List _buildArchive(List<Map<String, Object?>> entries) {
  final contents = <String, Map<String, Object?>>{
    for (final e in entries) e['name']! as String: e,
  };
  final cache = <String, Uint8List>{};
  Uint8List bytesOf(String name) => cache.putIfAbsent(name, () {
    final entry = contents[name];
    if (entry == null) throw StateError('no entry $name to hash');
    return _contentBytes((entry['content']! as Map).cast<String, Object?>(), (
      other,
    ) {
      // Only the manifest refers to other entries; hashing the manifest
      // itself would be circular.
      expect(other, isNot(name), reason: 'circular \$sha256 reference');
      return sha256Hex(bytesOf(other));
    });
  });
  return buildZip([
    for (final e in entries)
      () {
        final kind = (e['kind'] as String?) ?? 'file';
        final method = (e['method'] as String?) ?? 'deflate';
        expect(kind, isIn(['file', 'symlink', 'directory', 'fifo']));
        expect(method, isIn(['deflate', 'stored']));
        return ZipEntry(
          e['name']! as String,
          bytesOf(e['name']! as String),
          method: method == 'stored' ? 0 : 8,
          externalAttributes: switch (kind) {
            'symlink' => unixSymlink,
            'directory' => unixDirectory,
            'fifo' => unixFifo,
            _ => unixRegularFile,
          },
        );
      }(),
  ]);
}

Set<String> _codesOf(Map<String, Object?> file, String key) {
  final out = <String>{};
  for (final c in (file[key]! as List<Object?>).cast<Map<String, Object?>>()) {
    final expected = c['expected']! as Map<String, Object?>;
    if (expected['ok'] == false) {
      out.add(expected['code']! as String);
      for (final e
          in (expected['errors'] as List<Object?>? ?? const [])
              .cast<Map<String, Object?>>()) {
        out.add(e['code']! as String);
      }
    }
  }
  return out;
}

void main() {
  final fixtures = FixtureSet.read();
  final package = _load('package.json');
  final cases = (package['cases']! as List<Object?>)
      .cast<Map<String, Object?>>();

  late Directory tmp;
  late Directory base;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('package_vectors_test_');
    base = Directory('${tmp.path}/staging')..createSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  group('the committed vector files are current and well formed', () {
    test('they are exactly what tools/plugin-fixtures generates', () {
      final generated = generateVectors(fixtures.root);
      expect(generated.keys.toSet(), {
        'allowlist.json',
        'canonical.json',
        'contracts.json',
        'fetch-safety.json',
        'host-services.json',
        'manifest.json',
        'package.json',
        'sandbox-results.json',
      });
      for (final MapEntry(key: name, value: bytes) in generated.entries) {
        final committed = File('${_vectorsDir().path}/$name').readAsBytesSync();
        expect(
          committed,
          bytes,
          reason: '$name is stale: run `make plugin-fixtures` and commit',
        );
      }
      final onDisk = {
        for (final e in _vectorsDir().listSync())
          if (e is File && e.path.endsWith('.json')) e.uri.pathSegments.last,
      };
      expect(onDisk, generated.keys.toSet(), reason: 'unexpected vector file');
    });

    test('the README exists', () {
      expect(File('${_vectorsDir().path}/README.md').existsSync(), isTrue);
    });

    test('package.json header matches the host', () {
      expect(package['format'], 1);
      expect(package['fixtureBase'], fixtureBase);
      expect(package['keyring'], 'keys/keyring.json');
      expect(package['limits'], {
        'maxPackageBytes': maxPackageBytes,
        'maxManifestBytes': maxManifestBytes,
        'maxIconBytes': maxIconBytes,
        'maxSignatureBytes': maxSignatureBytes,
        'maxArchiveBytes': maxArchiveBytes,
        'maxArchiveEntries': maxArchiveEntries,
        'maxEntryNameBytes': maxEntryNameBytes,
        'maxPackageFileNameLength': maxPackageFileNameLength,
      });
    });

    test('every case is well formed, names are unique, fixtures exist', () {
      final names = <String>{};
      final fixtureFiles = <String>{};
      for (final c in cases) {
        final where = 'case ${c['name']}';
        expect(
          c.keys.toSet().difference({
            'name',
            'description',
            'archive',
            'expected',
          }),
          isEmpty,
          reason: where,
        );
        expect(names.add(c['name']! as String), isTrue, reason: where);
        expect(c['description'], isA<String>(), reason: where);
        final archive = (c['archive']! as Map).cast<String, Object?>();
        expect(archive.keys, hasLength(1), reason: where);
        if (archive.containsKey('fixture')) {
          final file = archive['fixture']! as String;
          fixtureFiles.add(file);
          expect(
            File('${fixtures.root.path}/$file').existsSync(),
            isTrue,
            reason: '$where: missing fixture $file',
          );
        } else {
          expect(archive.keys.single, 'entries', reason: where);
          for (final e
              in (archive['entries']! as List<Object?>)
                  .cast<Map<String, Object?>>()) {
            expect(
              e.keys.toSet().difference({'name', 'content', 'method', 'kind'}),
              isEmpty,
              reason: where,
            );
          }
        }
        final expected = (c['expected']! as Map).cast<String, Object?>();
        if (expected['ok'] == true) {
          expect(expected.keys.toSet(), {'ok', 'trust'}, reason: where);
        } else {
          expect(expected.keys.toSet(), {'ok', 'code'}, reason: where);
          expect(
            PackageErrorCode.fromCode(expected['code']! as String),
            isNotNull,
            reason: where,
          );
        }
      }
      expect(fixtureFiles, {
        ...fixtures.corpus.map((i) => i.file),
        ...fixtures.good.map((i) => i.file),
      }, reason: 'every fixture of the set has a vector, and no other');
    });
  });

  group('package vectors', () {
    for (final c in cases) {
      test('${c['name']}: ${c['description']}', () async {
        final archive = (c['archive']! as Map).cast<String, Object?>();
        final File file;
        if (archive.containsKey('fixture')) {
          file = File('${fixtures.root.path}/${archive['fixture']}');
        } else {
          file = File('${tmp.path}/archive.golpo')
            ..writeAsBytesSync(
              _buildArchive(
                (archive['entries']! as List<Object?>)
                    .cast<Map<String, Object?>>(),
              ),
            );
        }
        final result = await runPipeline(file, base, fixtures.keyring);
        final expected = (c['expected']! as Map).cast<String, Object?>();
        if (expected['ok'] == true) {
          expect(
            result.rejected,
            isNull,
            reason: 'rejected: ${result.rejected?.errors.join(', ')}',
          );
          expect(trustName(result.verified!.trust), expected['trust']);
          await result.verified!.staged.discard();
        } else {
          expect(
            result.code?.code ?? 'accepted',
            expected['code'],
            reason: result.rejected?.errors.join(', '),
          );
        }
        expect(base.listSync(), isEmpty, reason: 'nothing may stay in staging');
      });
    }
  });

  group('coverage', () {
    final exceptions = (package['coverageExceptions']! as Map)
        .cast<String, String>();
    final covered = {
      ..._codesOf(package, 'cases'),
      ..._codesOf(_load('manifest.json'), 'cases'),
      ..._codesOf(_load('manifest.json'), 'apiCompatibility'),
      ...{
        for (final c
            in (_load('allowlist.json')['patternCases']! as List<Object?>)
                .cast<Map<String, Object?>>())
          if ((c['expected']! as Map)['ok'] == false)
            (c['expected']! as Map)['code']! as String,
      },
    };

    test('every error code is covered by a vector or excepted', () {
      final missing = [
        for (final code in PackageErrorCode.values)
          if (!covered.contains(code.code) &&
              !exceptions.containsKey(code.code))
            code.code,
      ];
      expect(missing, isEmpty, reason: 'no vector raises $missing');
    });

    test('every package.* code a package vector can raise has one', () {
      final inPackage = _codesOf(package, 'cases');
      final missing = [
        for (final code in PackageErrorCode.values)
          if (code.code.startsWith('package.') &&
              !inPackage.contains(code.code) &&
              !exceptions.containsKey(code.code))
            code.code,
      ];
      expect(missing, isEmpty, reason: 'no package vector raises $missing');
    });

    test('exceptions name real codes that no vector covers', () {
      for (final entry in exceptions.entries) {
        expect(PackageErrorCode.fromCode(entry.key), isNotNull);
        expect(entry.value, isNotEmpty);
        if (entry.key.startsWith('package.api-')) {
          // Covered by manifest.json, but not expressible as a package.
          expect(_codesOf(package, 'cases'), isNot(contains(entry.key)));
        } else {
          expect(
            covered,
            isNot(contains(entry.key)),
            reason: 'drop ${entry.key}',
          );
        }
      }
    });
  });
}
