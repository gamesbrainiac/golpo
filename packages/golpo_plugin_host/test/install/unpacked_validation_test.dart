// Tests of the validation of staged unpacked packages (task 1.15 of
// add-plugin-runtime; design D9, D15; plugin-package spec, "Unpacked form is
// verified like an archive"). Every package goes through the real
// UnpackedSource with a fake host, then UnpackedPackageValidator; every
// rejection is checked for staging residue and writes outside staging, and
// every fixture is compared with the archive path for the same files.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/generator.dart' show generateUnpackedFixtures;
import 'package:test/test.dart';

import '../support/fixture_set.dart';
import '../support/package_archive.dart';
import '../support/package_signer.dart';
import '../support/unpacked_host.dart';
import '../support/zip_builder.dart';

/// One entry of `unpacked.json`.
class _Item {
  _Item(Map<String, Object?> json)
    : name = json['name']! as String,
      description = json['description']! as String,
      fileNames = (json['files']! as List<Object?>).cast<String>(),
      expectedTrust = json['expectedTrust'] as String?,
      expectedCode = json['expectedCode'] as String?;

  final String name;
  final String description;
  final List<String> fileNames;
  final String? expectedTrust;
  final String? expectedCode;

  Map<String, List<int>> files(Directory root) => {
    for (final f in fileNames)
      f: File('${root.path}/$name/$f').readAsBytesSync(),
  };
}

late FixtureSet _set;
late Directory _root;
late List<_Item> _items;
late Directory _parent;
late Directory _base;

_Item _item(String name) => _items.firstWhere((i) => i.name == name);

/// What staging plus validation gave.
final class _Outcome {
  _Outcome.accepted(ValidatedUnpackedPackage this.validated) : errors = null;
  _Outcome.rejected(List<PackageError> this.errors) : validated = null;

  final ValidatedUnpackedPackage? validated;
  final List<PackageError>? errors;

  PackageError get error {
    final e = errors;
    if (e == null) fail('accepted, trust ${validated!.package.trust}');
    return e.first;
  }

  String get result =>
      validated == null ? error.codeName : trustName(validated!.package.trust);
}

/// Stages [files] from a fake host and validates them; on rejection checks
/// that nothing is left under the staging base or written beside it.
Future<_Outcome> _run(
  Map<String, List<int>> files, {
  UnpackedPackageValidator? validator,
  Future<void> Function(StagedPackage staged)? beforeValidation,
}) async {
  final before = snapshot(_parent);
  final v = validator ?? UnpackedPackageValidator(keyring: _set.keyring);
  try {
    final staged = await UnpackedSource(
      stagingBase: _base,
      fetcher: FakeUnpackedHost.beside(files),
    ).stage(testManifestUrl);
    await beforeValidation?.call(staged);
    return _Outcome.accepted(await v.validate(staged));
  } on PackageException catch (e) {
    expect(_base.listSync(), isEmpty, reason: 'staging must be removed');
    expect(snapshot(_parent), before, reason: 'nothing written outside');
    return _Outcome.rejected(e.errors);
  }
}

/// The archive path for the same files: the installer's reader, verifier
/// and API check.
Future<String> _archiveResult(Map<String, List<int>> files) async {
  final base = Directory('${_parent.path}/archive')..createSync();
  try {
    final staged = await ArchiveReader(stagingBase: base).readBytes(
      buildZip([for (final e in files.entries) ZipEntry(e.key, e.value)]),
    );
    final verified = await PackageVerifier(keyring: _set.keyring)
        .verify(staged);
    await staged.discard();
    if (checkApiCompatibility(verified.manifest.apiVersion)
        case ApiIncompatible(:final error)) {
      return error.codeName;
    }
    return trustName(verified.trust);
  } on PackageException catch (e) {
    return e.error.codeName;
  } finally {
    base.deleteSync(recursive: true);
  }
}

Map<String, List<int>> _signedFiles(List<ZipEntry> entries) => {
  for (final e in entries) e.name: e.data,
};

void main() {
  setUpAll(() {
    _set = FixtureSet.read();
    _root = Directory('${_set.root.parent.path}/unpacked');
    final index = jsonDecode(
      File('${_root.path}/unpacked.json').readAsStringSync(),
    ) as Map<String, Object?>;
    _items = [
      for (final i in (index['items']! as List<Object?>))
        _Item(i! as Map<String, Object?>),
    ];
  });

  setUp(() {
    _parent = Directory.systemTemp.createTempSync('golpo_unpacked_valid_');
    _base = Directory('${_parent.path}/base')..createSync();
    File('${_parent.path}/sentinel.txt').writeAsStringSync('keep');
  });

  tearDown(() async {
    if (_parent.existsSync()) await _parent.delete(recursive: true);
  });

  group('fixtures (tools/plugin-fixtures, unpacked.json)', () {
    test('the committed set is what the generator writes, and small', () async {
      final generated = await generateUnpackedFixtures();
      final committed = <String, Uint8List>{
        for (final e in _root.listSync(recursive: true))
          if (e is File)
            e.path.substring(_root.path.length + 1): e.readAsBytesSync(),
      };
      expect(
        committed.keys.toSet(),
        generated.keys.toSet(),
        reason: 'run `make plugin-fixtures`',
      );
      for (final path in generated.keys) {
        expect(
          committed[path],
          generated[path],
          reason: '$path is stale: run `make plugin-fixtures`',
        );
      }
      final total = committed.values.fold(0, (s, b) => s + b.length);
      expect(total, lessThan(64 * 1024));
    });

    test('the index and the directories match one to one', () {
      final dirs = {
        for (final d in _root.listSync())
          if (d is Directory)
            d.uri.pathSegments.where((s) => s.isNotEmpty).last,
      };
      expect(dirs, {for (final i in _items) i.name});
      for (final i in _items) {
        expect(
          (i.expectedTrust == null) != (i.expectedCode == null),
          isTrue,
          reason: '${i.name} needs exactly one expectation',
        );
        final listed = {
          for (final f in Directory('${_root.path}/${i.name}').listSync())
            f.uri.pathSegments.last,
        };
        expect(listed, i.fileNames.toSet(), reason: i.name);
      }
    });

    test('every fixture gives its expected trust or code', () async {
      final mismatches = <String>[];
      for (final i in _items) {
        final outcome = await _run(i.files(_root));
        final expected = i.expectedTrust ?? i.expectedCode;
        if (outcome.result != expected) {
          mismatches.add(
            '${i.name}: expected $expected, got ${outcome.result}',
          );
        }
        if (outcome.validated case final v?) await v.package.staged.discard();
      }
      expect(mismatches, isEmpty);
    });

    test('every fixture gives what the archive path gives for the same '
        'files', () async {
      final differences = <String>[];
      for (final i in _items) {
        final files = i.files(_root);
        final outcome = await _run(files);
        if (outcome.validated case final v?) await v.package.staged.discard();
        final archive = await _archiveResult(files);
        if (outcome.result != archive) {
          differences.add(
            '${i.name}: unpacked ${outcome.result}, '
            'archive $archive',
          );
        }
      }
      expect(differences, isEmpty);
    });

    test('the good archive fixtures served unpacked keep their trust, '
        'publisher key and hashes', () async {
      for (final g in _set.good) {
        final archiveBase = Directory('${_parent.path}/archive')..createSync();
        final staged = await ArchiveReader(stagingBase: archiveBase)
            .readFile(_set.fileOf(g));
        final files = {
          for (final f in staged.files) f.name: File(f.path).readAsBytesSync(),
        };
        final archive = await PackageVerifier(keyring: _set.keyring)
            .verify(staged);
        archiveBase.deleteSync(recursive: true);

        final outcome = await _run(files);
        final unpacked = outcome.validated;
        expect(unpacked, isNotNull, reason: '${g.name}: ${outcome.errors}');
        final package = unpacked!.package;
        expect(trustName(package.trust), g.expected, reason: g.name);
        expect(package.trust.runtimeType, archive.trust.runtimeType);
        expect(package.trust.publisherKey, archive.trust.publisherKey);
        expect(package.hashes.bundle, archive.hashes.bundle);
        expect(package.hashes.icon, archive.hashes.icon);
        expect(package.canonicalManifest, archive.canonicalManifest);
        expect(unpacked.apiVersion, archive.manifest.apiVersion);
        await package.staged.discard();
      }
    });
  });

  group('the mandatory bundle hash', () {
    test(
      'Missing hash is rejected: package.hash-missing on bundle.sha256',
      () async {
        for (final name in [
          'hash-missing',
          'hash-missing-signed',
          'hash-null',
        ]) {
          final error = (await _run(_item(name).files(_root))).error;
          expect(error.code, PackageErrorCode.packageHashMissing, reason: name);
          expect(error.field, 'bundle.sha256', reason: name);
          expect(error.value, isNull, reason: 'no value is echoed');
        }
      },
    );

    test('a hash that is not 64 lowercase hex digits is '
        'manifest.invalid-field, never a mismatch', () async {
      for (final name in [
        'hash-uppercase',
        'hash-not-hex',
        'hash-too-short',
        'hash-with-prefix',
      ]) {
        final error = (await _run(_item(name).files(_root))).error;
        expect(error.code, PackageErrorCode.manifestInvalidField, reason: name);
        expect(error.field, 'bundle.sha256', reason: name);
      }
    });

    test('Hash mismatch: any change of the bundle bytes is '
        'package.hash-mismatch on bundle.sha256', () async {
      for (final name in [
        'hash-of-other-file',
        'bundle-one-byte-modified',
        'bundle-truncated',
        'bundle-extended',
        'bundle-swapped',
        'manifest-swapped',
      ]) {
        final error = (await _run(_item(name).files(_root))).error;
        expect(error.code, PackageErrorCode.packageHashMismatch, reason: name);
        expect(error.field, 'bundle.sha256', reason: name);
        expect(
          error.detail,
          isNot(contains(sha256Hex(utf8.encode(bundleSource)))),
        );
      }
    });

    test('a changed icon is package.hash-mismatch on icon.sha256', () async {
      final error = (await _run(_item('icon-modified').files(_root))).error;
      expect(error.code, PackageErrorCode.packageHashMismatch);
      expect(error.field, 'icon.sha256');
    });

    test('the hash is computed over the staged bytes on disk', () async {
      final files = _item('first-party-signed').files(_root);
      final outcome = await _run(
        files,
        beforeValidation: (staged) async {
          final bundle = File(staged.bundle.path);
          final bytes = bundle.readAsBytesSync()..[3] ^= 0x01;
          bundle.writeAsBytesSync(bytes);
        },
      );
      expect(outcome.error.code, PackageErrorCode.packageHashMismatch);
    });

    test('a staged manifest changed on disk after it was read is '
        'package.unreadable', () async {
      final outcome = await _run(
        _item('unsigned').files(_root),
        beforeValidation: (staged) async {
          File(staged.manifest.path).writeAsStringSync('{}');
        },
      );
      expect(outcome.error.code, PackageErrorCode.packageUnreadable);
      expect(outcome.error.field, 'manifest.json');
    });
  });

  group('signature', () {
    test('Signed unpacked package: attributed to its publisher exactly as an '
        'archive', () async {
      final signer = await TestSigningKey.fromLabel('unpacked publisher');
      final files = _signedFiles(await signedPackageEntries(signer));
      for (final (trust, expected) in [
        (TrustLevel.firstParty, FirstPartySigned),
        (TrustLevel.unverified, PublisherSigned),
      ]) {
        final validator = UnpackedPackageValidator(
          keyring: InMemoryKeyring([KeyringEntry(signer.key, trust)]),
        );
        final v = (await _run(files, validator: validator)).validated!;
        expect(v.package.trust.runtimeType, expected);
        expect(v.package.trust.publisherKey, signer.key);
        expect(v.package.trust.level, trust);
        await v.package.staged.discard();
      }
    });

    test(
      'a signature for another manifest, an edited manifest and a '
      'stripped signature are package.bad-signature, never unsigned',
      () async {
        for (final name in [
          'signature-of-other-manifest',
          'manifest-edited-after-signing',
          'signature-stripped',
        ]) {
          final error = (await _run(_item(name).files(_root))).error;
          expect(
            error.code,
            PackageErrorCode.packageBadSignature,
            reason: name,
          );
          expect(error.field, 'signature', reason: name);
        }
      },
    );

    test('the served manifest need not be canonical: the signature covers '
        'the canonical form', () async {
      final files = _item('signed-non-canonical-manifest').files(_root);
      final text = utf8.decode(files['manifest.json']!);
      final canonical = utf8.decode(
        canonicalJson(jsonDecode(text) as Map<String, Object?>),
      );
      expect(text, isNot(canonical));
      final v = (await _run(files)).validated!;
      expect(v.package.trust, isA<FirstPartySigned>());
      expect(utf8.decode(v.package.canonicalManifest), canonical);
      expect(v.package.manifestBytes, files['manifest.json']);
      await v.package.staged.discard();
    });

    test(
      'a duplicate key in a signed manifest is manifest.duplicate-key',
      () async {
        final files = _item('first-party-signed').files(_root);
        final text = utf8.decode(files['manifest.json']!);
        files['manifest.json'] = utf8.encode(
          '${text.substring(0, text.length - 1)},"id":"org.example.other"}',
        );
        final error = (await _run(files)).error;
        expect(error.code, PackageErrorCode.manifestDuplicateKey);
      },
    );
  });

  group('API version', () {
    test('Newer API minor: package.api-too-new', () async {
      final files = _signedFiles(
        await signedPackageEntries(null, overrides: {'apiVersion': '1.4'}),
      );
      final outcome = await _run(
        files,
        validator: UnpackedPackageValidator(
          keyring: _set.keyring,
          hostApi: const HostApiSupport(major: 1, minor: 3),
        ),
      );
      expect(outcome.error.code, PackageErrorCode.packageApiTooNew);
      expect(outcome.error.message.toLowerCase(), contains('update the app'));
    });

    test('a compatible older minor is accepted and negotiated', () async {
      final files = _signedFiles(
        await signedPackageEntries(null, overrides: {'apiVersion': '1.1'}),
      );
      final v = (await _run(
        files,
        validator: UnpackedPackageValidator(
          keyring: _set.keyring,
          hostApi: const HostApiSupport(major: 1, minor: 3),
        ),
      )).validated!;
      expect(v.apiVersion, const ApiVersion(1, 1));
      await v.package.staged.discard();
    });

    test('newer and retired majors refuse the install', () async {
      for (final (name, code) in [
        ('api-newer-minor', PackageErrorCode.packageApiTooNew),
        ('api-newer-major', PackageErrorCode.packageApiTooNew),
        ('api-retired-major', PackageErrorCode.packageApiUnsupported),
      ]) {
        final error = (await _run(_item(name).files(_root))).error;
        expect(error.code, code, reason: name);
      }
    });
  });

  group('order', () {
    test('a missing hash is reported before a bad signature', () async {
      final files = _item('hash-missing-signed').files(_root);
      files['signature'] = _item('signature-of-other-manifest')
          .files(_root)['signature']!;
      final error = (await _run(files)).error;
      expect(error.code, PackageErrorCode.packageHashMissing);
    });

    test('a bad signature is reported before a bundle mismatch, as for an '
        'archive', () async {
      final files = _item('signature-of-other-manifest').files(_root);
      files['plugin.js'] = utf8.encode('globalThis.x = 1;\n');
      expect(
        (await _run(files)).error.code,
        PackageErrorCode.packageBadSignature,
      );
      expect(await _archiveResult(files), 'package.bad-signature');
    });

    test(
      'the API version is checked only after the hash and signature',
      () async {
        final files = _item('api-newer-major').files(_root);
        files['plugin.js'] = utf8.encode('globalThis.x = 1;\n');
        expect(
          (await _run(files)).error.code,
          PackageErrorCode.packageHashMismatch,
        );
      },
    );

    test('App Store-safe mode refuses before anything else and removes the '
        'staging', () async {
      final outcome = await _run(
        _item('hash-missing').files(_root),
        validator: UnpackedPackageValidator(
          keyring: _set.keyring,
          storeSafe: true,
        ),
      );
      expect(outcome.error.code, PackageErrorCode.packageUnpackedDisabled);
    });
  });

  group('the bundle is never parsed', () {
    test('bundles no parser accepts pass with their own hash and fail with '
        'package.hash-mismatch otherwise', () async {
      for (final (name, result) in [
        ('syntax-error-bundle-matching-hash', 'unsigned'),
        ('binary-bundle-matching-hash', 'unsigned'),
        ('syntax-error-bundle-wrong-hash', 'package.hash-mismatch'),
        ('binary-bundle-wrong-hash', 'package.hash-mismatch'),
      ]) {
        final outcome = await _run(_item(name).files(_root));
        expect(outcome.result, result, reason: name);
        if (outcome.validated case final v?) await v.package.staged.discard();
      }
    });

    test('a bundle near the 5 MB budget is only hashed', () async {
      final big = Uint8List(maxPackageBytes - 64 * 1024);
      for (var i = 0; i < big.length; i++) {
        big[i] = (i * 31 + 7) & 0xFF;
      }
      big[0] = 0x2F; // '/', no forbidden magic
      final manifest = manifestBytes(bundle: big);
      final ok = await _run({'manifest.json': manifest, 'plugin.js': big});
      expect(ok.result, 'unsigned');
      await ok.validated!.package.staged.discard();

      final tampered = Uint8List.fromList(big)..[big.length - 1] ^= 0x01;
      final bad = await _run({
        'manifest.json': manifest,
        'plugin.js': tampered,
      });
      expect(bad.error.code, PackageErrorCode.packageHashMismatch);
    });

    test('the validation library cannot reach the plugin runtime', () {
      final lib = _libDir();
      final seen = <String>{};
      final pending = ['src/install/unpacked_validation.dart'];
      final dartImports = <String>{};
      while (pending.isNotEmpty) {
        final path = pending.removeLast();
        if (!seen.add(path)) continue;
        final text = File('${lib.path}/$path').readAsStringSync();
        for (final m in _directive.allMatches(text)) {
          final target = m[1]!;
          if (target.startsWith('dart:')) {
            dartImports.add(target);
          } else if (target.startsWith('package:golpo_plugin_host/')) {
            pending.add(target.substring('package:golpo_plugin_host/'.length));
          } else if (!target.contains(':')) {
            pending.add(_normalize('${_dirOf(path)}$target'));
          }
        }
      }
      expect(seen, contains('src/install/package_verifier.dart'));
      for (final path in seen) {
        expect(
          path,
          isNot(matches(r'^src/(runtime|native|gateway|services)/')),
          reason: 'unpacked validation must not depend on plugin execution',
        );
      }
      expect(dartImports, isNot(contains('dart:ffi')));
      expect(dartImports, isNot(contains('dart:isolate')));
    });
  });

  group('the installer cannot skip validation', () {
    test('only unpacked_validation.dart makes a ValidatedUnpackedPackage', () {
      final makers = <String>[];
      final readers = <String>[];
      for (final f in _libDir().listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        final text = f.readAsStringSync();
        final rel = f.path.substring(_libDir().path.length + 1);
        if (text.contains('ValidatedUnpackedPackage._(')) makers.add(rel);
        if (text.contains('UnpackedSource')) readers.add(rel);
      }
      expect(makers, ['src/install/unpacked_validation.dart']);
      // A new consumer of the adapter must hand its StagedPackage to
      // UnpackedPackageValidator; add it here once it does. The manifest
      // link (task 5.23) stages for the installer, which validates every
      // staging source with UnpackedPackageValidator; the manifest file
      // (task 5.25) stages the same way from picked bytes.
      expect(readers.toSet(), {
        'src/install/manifest_file.dart',
        'src/install/manifest_link.dart',
        'src/install/unpacked_source.dart',
        'src/install/unpacked_validation.dart',
      });
    });
  });
}

final _directive = RegExp(
  r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]''',
  multiLine: true,
);

Directory _libDir() => [
  Directory('lib'),
  Directory('packages/golpo_plugin_host/lib'),
].firstWhere((d) => File('${d.path}/golpo_plugin_host.dart').existsSync());

String _dirOf(String path) => path.substring(0, path.lastIndexOf('/') + 1);

String _normalize(String path) {
  final out = <String>[];
  for (final part in path.split('/')) {
    if (part == '..') {
      out.removeLast();
    } else if (part != '.') {
      out.add(part);
    }
  }
  return out.join('/');
}
