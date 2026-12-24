/// Cross-implementation compatibility of the UNPACKED form, both directions,
/// with the two real programs run fresh in this test (task REF-120 of
/// add-reference-plugins; sibling of `sdk_interop_test.dart`, which does the
/// same for `.golpo` archives).
///
/// * Dart to SDK: runs `tools/plugin-fixtures/bin/generate_unpacked.dart`
///   into a temporary directory, then `golpo-plugin verify <dir>` (the real
///   CLI, in a child process) on every unpacked fixture. Good ones must be
///   accepted as signed or unsigned like the index says; hostile ones must
///   fail with the index's `expectedCode`.
/// * SDK to Dart: runs `golpo-plugin pack --unpacked` (unsigned, and
///   `--sign --key` with each TEST ONLY fixture key) on the SDK-packed sample
///   sources, then the installer's [UnpackedSource] (served by a fake web
///   host from the directory's files) and [UnpackedPackageValidator]. An
///   edited bundle or manifest must fail with the same error code in the CLI
///   and in the installer.
///
/// Needs `node` and a built SDK (`packages/plugin_sdk/dist`, made by
/// `npm ci`). A missing prerequisite fails the test with the reason; it never
/// skips. Keys are the public TEST ONLY fixture keys only.
@Timeout(Duration(seconds: 120))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/fixture_set.dart';
import '../support/unpacked_host.dart';

Directory _repoRoot() {
  var dir = Directory.current.absolute;
  while (true) {
    if (File('${dir.path}/packages/plugin_sdk/bin/golpo-plugin.js')
        .existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) throw StateError('repository root not found');
    dir = parent;
  }
}

class _Out {
  _Out(this.code, this.text);
  final int code;
  final String text;
}

/// PKCS#8 prefix of an Ed25519 private key; the 32-byte seed follows.
const _pkcs8Prefix = '302e020100300506032b657004220420';

void main() {
  final root = _repoRoot();
  final cli = '${root.path}/packages/plugin_sdk/bin/golpo-plugin.js';
  late Directory tmp;

  setUpAll(() {
    if (!File('${root.path}/packages/plugin_sdk/dist/cli.js').existsSync()) {
      fail(
        'packages/plugin_sdk/dist/cli.js is missing: run '
        '`npm --prefix packages/plugin_sdk ci` (its prepare step builds it)',
      );
    }
    tmp = Directory.systemTemp.createTempSync('sdk_interop_unpacked_test_');
  });
  tearDownAll(() => tmp.deleteSync(recursive: true));

  Future<_Out> sdk(List<String> args) async {
    final r = await Process.run('node', [
      cli,
      ...args,
    ], workingDirectory: root.path);
    return _Out(r.exitCode, '${r.stdout}${r.stderr}');
  }

  Map<String, Object?> readJson(String path) =>
      jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>;

  group('Dart-generated unpacked fixtures verify in the SDK', () {
    late Directory gen;
    late List<Map<String, Object?>> index;

    setUpAll(() async {
      gen = Directory('${tmp.path}/unpacked-fixtures');
      final r = await Process.run(Platform.resolvedExecutable, [
        'run',
        'tools/plugin-fixtures/bin/generate_unpacked.dart',
        '--out',
        gen.path,
      ], workingDirectory: root.path);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      index = (readJson('${gen.path}/unpacked.json')['items']! as List<Object?>)
          .cast<Map<String, Object?>>();
      expect(index, isNotEmpty);
    });

    test(
      'every good directory is accepted, signed or unsigned as indexed',
      () async {
        final good = index.where((i) => i['expectedTrust'] != null).toList();
        expect(good, isNotEmpty);
        for (final item in good) {
          final name = item['name']! as String;
          final r = await sdk([
            'verify',
            '${gen.path}/$name',
            '--allow-unsigned',
          ]);
          expect(r.code, 0, reason: '$name: ${r.text}');
          final unsigned = item['expectedTrust'] == 'unsigned';
          expect(
            r.text.contains('signed by key id'),
            !unsigned,
            reason: '$name: ${r.text}',
          );
          if (!unsigned) {
            // A signed directory also passes without the unsigned allowance.
            final strict = await sdk(['verify', '${gen.path}/$name']);
            expect(strict.code, 0, reason: '$name: ${strict.text}');
          }
        }
      },
    );

    test(
      'every hostile directory fails with the code its index expects',
      () async {
        const hostApiCodes = {'package.api-too-new', 'package.api-unsupported'};
        final bad = index.where((i) => i['expectedCode'] != null).toList();
        expect(bad, isNotEmpty);
        for (final item in bad) {
          final name = item['name']! as String;
          final r = await sdk([
            'verify',
            '${gen.path}/$name',
            '--allow-unsigned',
          ]);
          // The host API check is the app's, not the SDK's: the SDK has no
          // idea which API versions a host supports, so it accepts these.
          if (hostApiCodes.contains(item['expectedCode'])) {
            expect(r.code, 0, reason: '$name: ${r.text}');
            continue;
          }
          expect(r.code, 1, reason: '$name accepted: ${r.text}');
          final first = RegExp(
            r'^\s+([a-z-]+\.[a-z-]+)\s',
            multiLine: true,
          ).firstMatch(r.text)?.group(1);
          expect(first, item['expectedCode'], reason: '$name: ${r.text}');
        }
      },
    );
  });

  group('SDK-packed unpacked directories pass the installer validation', () {
    late FixtureSet fixtures;
    late Directory base;
    late Directory work;

    setUpAll(() {
      fixtures = FixtureSet.read();
      base = Directory('${tmp.path}/staging')..createSync();
      work = Directory('${tmp.path}/work')..createSync();
    });

    /// A fresh copy of the sample sources.
    Directory sources(String name) {
      final dst = Directory('${work.path}/$name-src')..createSync();
      final src = Directory(
        '${root.path}/packages/plugin_sdk/test/fixtures/sdk-packed/src',
      );
      for (final f in src.listSync().whereType<File>()) {
        f.copySync('${dst.path}/${f.uri.pathSegments.last}');
      }
      return dst;
    }

    /// PEM of the TEST ONLY key labelled [label] in `keys.json`.
    File keyFile(String label) {
      final key =
          (readJson('${fixtures.root.path}/keys/keys.json')['keys']!
                  as List<Object?>)
              .cast<Map<String, Object?>>()
              .firstWhere((k) => k['label'] == label);
      final der = Uint8List.fromList([
        for (final s in [_pkcs8Prefix, key['seedHex']! as String])
          for (var i = 0; i < s.length; i += 2)
            int.parse(s.substring(i, i + 2), radix: 16),
      ]);
      final pem = StringBuffer('-----BEGIN PRIVATE KEY-----\n');
      final b64 = base64.encode(der);
      for (var i = 0; i < b64.length; i += 64) {
        pem.writeln(
          b64.substring(i, i + 64 > b64.length ? b64.length : i + 64),
        );
      }
      pem.writeln('-----END PRIVATE KEY-----');
      final file = File('${work.path}/${label.hashCode}.key')
        ..writeAsStringSync(pem.toString());
      Process.runSync('chmod', ['600', file.path]);
      return file;
    }

    /// `pack --unpacked` into a fresh directory; [label] null is unsigned.
    Future<Directory> pack(String name, {String? label}) async {
      final out = '${work.path}/$name';
      final args = label == null
          ? ['--allow-unsigned']
          : ['--sign', '--key', keyFile(label).path];
      final r = await sdk([
        'pack',
        sources(name).path,
        '--unpacked',
        ...args,
        '--out',
        out,
      ]);
      expect(r.code, 0, reason: r.text);
      return Directory(out);
    }

    Map<String, List<int>> filesOf(Directory dir) => {
      for (final f in dir.listSync().whereType<File>())
        f.uri.pathSegments.last: f.readAsBytesSync(),
    };

    /// The installer's unpacked path over [files] served beside the manifest.
    /// Returns the trust name, or the first error code.
    Future<String> install(Map<String, List<int>> files) async {
      try {
        final staged = await UnpackedSource(
          stagingBase: base,
          fetcher: FakeUnpackedHost.beside(files),
        ).stage(testManifestUrl);
        final validated = await UnpackedPackageValidator(
          keyring: fixtures.keyring,
          storeSafe: false,
        ).validate(staged);
        final trust = trustName(validated.package.trust);
        expect(validated.package.manifest.id, 'org.example.sdkpacked');
        await staged.discard();
        return trust;
      } on PackageException catch (e) {
        return e.error.codeName;
      }
    }

    /// The CLI's first error code on [dir], or `ok`.
    Future<String> cliVerdict(Directory dir) async {
      final r = await sdk(['verify', dir.path, '--allow-unsigned']);
      if (r.code == 0) return 'ok';
      return RegExp(
            r'^\s+([a-z-]+\.[a-z-]+)\s',
            multiLine: true,
          ).firstMatch(r.text)?.group(1) ??
          'unparsed: ${r.text}';
    }

    test('an unsigned directory is accepted as unsigned', () async {
      final dir = await pack('unsigned');
      expect(
        dir.listSync().map((e) => e.uri.pathSegments.last).toSet(),
        containsAll(['manifest.json']),
      );
      expect(File('${dir.path}/signature').existsSync(), isFalse);
      expect(await install(filesOf(dir)), 'unsigned');
      expect(await cliVerdict(dir), 'ok');
    });

    for (final (label, trust) in [
      ('golpo TEST ONLY first-party key', 'first-party'),
      ('golpo TEST ONLY pinned publisher key', 'publisher-signed-pinned'),
      ('golpo TEST ONLY unknown publisher key', 'publisher-signed-unknown'),
    ]) {
      test(
        'a directory signed with the $trust key is accepted as $trust',
        () async {
          final dir = await pack(trust, label: label);
          expect(File('${dir.path}/signature').existsSync(), isTrue);
          expect(await install(filesOf(dir)), trust);
          expect(await cliVerdict(dir), 'ok');
        },
      );
    }

    test(
      'an edited bundle fails on both sides with package.hash-mismatch',
      () async {
        for (final label in [null, 'golpo TEST ONLY first-party key']) {
          final dir = await pack(
            'bundle-${label ?? 'unsigned'}'.hashCode.toString(),
            label: label,
          );
          final manifest =
              readJson('${dir.path}/manifest.json')['bundle']!
                  as Map<String, Object?>;
          final bundle = File('${dir.path}/${manifest['file']}');
          final bytes = bundle.readAsBytesSync();
          bytes[bytes.length - 1] ^= 0x01;
          bundle.writeAsBytesSync(bytes);
          expect(await install(filesOf(dir)), 'package.hash-mismatch');
          expect(await cliVerdict(dir), 'package.hash-mismatch');
        }
      },
    );

    test('an edited manifest of a signed directory fails on both sides with package.bad-signature', () async {
      final dir = await pack(
        'edited-manifest',
        label: 'golpo TEST ONLY first-party key',
      );
      final manifest = readJson('${dir.path}/manifest.json');
      manifest['name'] = '${manifest['name']} (edited)';
      File('${dir.path}/manifest.json')
          .writeAsStringSync('${jsonEncode(manifest)}\n');
      expect(await install(filesOf(dir)), 'package.bad-signature');
      expect(await cliVerdict(dir), 'package.bad-signature');
    });

    test(
      'an edited bundle hash in an unsigned manifest fails on both sides',
      () async {
        final dir = await pack('edited-hash');
        final manifest = readJson('${dir.path}/manifest.json');
        final bundle = manifest['bundle']! as Map<String, Object?>;
        final sha = bundle['sha256']! as String;
        bundle['sha256'] = '${sha[0] == '0' ? '1' : '0'}${sha.substring(1)}';
        File('${dir.path}/manifest.json')
            .writeAsStringSync('${jsonEncode(manifest)}\n');
        final dart = await install(filesOf(dir));
        expect(dart, 'package.hash-mismatch');
        expect(await cliVerdict(dir), dart);
      },
    );

    test('the installer leaves no staging files behind', () {
      expect(base.listSync(), isEmpty);
    });
  });
}
