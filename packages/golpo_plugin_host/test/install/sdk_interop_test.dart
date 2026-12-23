/// Cross-implementation compatibility, both directions, with the two real
/// programs run fresh in this test (task REF-116 of add-reference-plugins;
/// design D4: "tools/plugin-fixtures/ generates packages in Dart and the SDK
/// verifies them, and the SDK packs packages that golpo_plugin_host's
/// installer validates").
///
/// The committed-file halves already exist: `sdk_packed_sample_test.dart` and
/// `sdk_signed_sample_test.dart` run committed SDK output through the
/// installer pipeline, and `packages/plugin_sdk/test/pack.test.ts` runs the
/// committed Dart fixtures through the SDK; each side has an "is current"
/// check. This file removes the dependency on those committed copies:
///
/// * Dart to SDK: runs `tools/plugin-fixtures/bin/generate.dart` into a
///   temporary directory, then `golpo-plugin verify` (the CLI, as a child
///   process) on every good and corpus package it wrote. Good packages must
///   verify with the signer the fixture index implies; corpus packages must
///   fail with the index's `expectedCode`.
/// * SDK to Dart: runs `golpo-plugin pack` (and `sign`, with the TEST ONLY
///   fixture keys) on the SDK-packed sample sources, then the installer's
///   [ArchiveReader] and [PackageVerifier] on the archives it wrote.
///
/// Needs `node` and a built SDK (`packages/plugin_sdk/dist`, made by
/// `npm ci`); both are part of `make check`'s setup. A missing prerequisite
/// fails the test with the reason; it never skips. Keys are the public TEST
/// ONLY fixture keys only.
@Timeout(Duration(seconds: 120))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/fixture_set.dart';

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
    tmp = Directory.systemTemp.createTempSync('sdk_interop_test_');
  });
  tearDownAll(() => tmp.deleteSync(recursive: true));

  Future<_Out> sdk(List<String> args, {String? cwd}) async {
    final r = await Process.run('node', [
      cli,
      ...args,
    ], workingDirectory: cwd ?? root.path);
    return _Out(r.exitCode, '${r.stdout}${r.stderr}');
  }

  Map<String, Object?> readJson(String path) =>
      jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>;

  List<Map<String, Object?>> items(String path) =>
      (readJson(path)['items']! as List<Object?>).cast<Map<String, Object?>>();

  group('Dart-generated packages verify in the SDK verifier', () {
    late Directory gen;
    late Map<String, String> trustByKeyId;

    setUpAll(() async {
      gen = Directory('${tmp.path}/generated')..createSync();
      final r = await Process.run(Platform.resolvedExecutable, [
        'run',
        'tools/plugin-fixtures/bin/generate.dart',
        '--out',
        gen.path,
      ], workingDirectory: root.path);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      trustByKeyId = {
        for (final k
            in (readJson('${gen.path}/keys/keyring.json')['keys']!
                    as List<Object?>)
                .cast<Map<String, Object?>>())
          k['keyId']! as String: k['trust']! as String,
      };
    });

    /// The SDK's verifier (`dist/commands/verify.js`, the code behind
    /// `golpo-plugin verify`) run over [files] in one node process: one
    /// JSON verdict per file, so 130 archives cost one start-up.
    Future<Map<String, Map<String, Object?>>> verdicts(
      List<String> files,
    ) async {
      const script = """
import { verifyArchiveFile } from process.argv[1];
for (const f of process.argv.slice(2)) {
  const v = verifyArchiveFile(f);
  console.log(JSON.stringify({ f, ok: v.ok, codes: v.ok ? [] : v.errors.map((e) => e.code), trust: v.ok ? v.trust : null }));
}
""";
      final verify = Uri.file(
        '${root.path}/packages/plugin_sdk/dist/commands/verify.js',
      ).toString();
      final r = await Process.run('node', [
        '--input-type=module',
        '-e',
        script.replaceFirst('process.argv[1]', jsonEncode(verify)),
        '--',
        verify,
        ...files,
      ], workingDirectory: root.path);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      return {
        for (final line in const LineSplitter().convert('${r.stdout}'))
          (jsonDecode(line) as Map<String, Object?>)['f']! as String:
              jsonDecode(line) as Map<String, Object?>,
      };
    }

    test(
      'every good package is accepted with the signer its index implies',
      () async {
        final good = items('${gen.path}/good.json');
        expect(good, isNotEmpty);
        final v = await verdicts([
          for (final i in good) '${gen.path}/${i['file']}',
        ]);
        for (final item in good) {
          final file = item['file']! as String;
          final verdict = v['${gen.path}/$file']!;
          expect(verdict['ok'], true, reason: '$file: ${verdict['codes']}');
          final trust = verdict['trust']! as Map<String, Object?>;
          final actual = trust['kind'] == 'unsigned'
              ? 'unsigned'
              : switch (trustByKeyId[trust['keyId']]) {
                  null => 'publisher-signed-unknown',
                  'first-party' => 'first-party',
                  _ => 'publisher-signed-pinned',
                };
          expect(actual, item['expectedTrust'], reason: file);
        }
      },
    );

    test(
      'every hostile package fails with the code its index expects',
      () async {
        final corpus = items('${gen.path}/corpus.json');
        expect(corpus, isNotEmpty);
        final v = await verdicts([
          for (final i in corpus) '${gen.path}/${i['file']}',
        ]);
        expect(v.length, corpus.length);
        for (final item in corpus) {
          final file = item['file']! as String;
          final verdict = v['${gen.path}/$file']!;
          expect(verdict['ok'], false, reason: '$file accepted');
          expect(
            (verdict['codes']! as List<Object?>).first,
            item['expectedCode'],
            reason: '${item['description']}',
          );
        }
      },
    );
  });

  group('SDK-packed packages pass the installer validation', () {
    late FixtureSet fixtures;
    late Directory base;
    late Directory work;

    setUpAll(() {
      fixtures = FixtureSet.read();
      base = Directory('${tmp.path}/staging')..createSync();
      work = Directory('${tmp.path}/work')..createSync();
    });

    /// A fresh copy of the sample sources, so `sign` writes beside the copy.
    Directory sources(String name) {
      final dst = Directory('${work.path}/$name')..createSync();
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

    Future<PipelineResult> install(String archive) =>
        runPipeline(File(archive), base, fixtures.keyring);

    test('a fresh unsigned pack is accepted as unsigned', () async {
      final src = sources('unsigned');
      final out = '${work.path}/unsigned.golpo';
      final r = await sdk(['pack', src.path, '--allow-unsigned', '--out', out]);
      expect(r.code, 0, reason: r.text);
      final result = await install(out);
      expect(result.rejected, isNull, reason: '${result.rejected?.errors}');
      expect(trustName(result.verified!.trust), 'unsigned');
      await result.verified!.staged.discard();
    });

    for (final (label, trust) in [
      ('golpo TEST ONLY first-party key', 'first-party'),
      ('golpo TEST ONLY pinned publisher key', 'publisher-signed-pinned'),
      ('golpo TEST ONLY unknown publisher key', 'publisher-signed-unknown'),
    ]) {
      test(
        'a fresh pack signed with the $trust key is accepted as $trust',
        () async {
          final src = sources(trust);
          final key = keyFile(label);
          final signed = await sdk(['sign', src.path, '--key', key.path]);
          expect(signed.code, 0, reason: signed.text);
          final out = '${work.path}/$trust.golpo';
          final packed = await sdk(['pack', src.path, '--out', out]);
          expect(packed.code, 0, reason: packed.text);
          final result = await install(out);
          expect(result.rejected, isNull, reason: '${result.rejected?.errors}');
          expect(trustName(result.verified!.trust), trust);
          expect(result.verified!.manifest.id, 'org.example.sdkpacked');
          await result.verified!.staged.discard();
        },
      );
    }

    test('a fresh pack is byte-identical to the committed SDK-packed sample', () {
      final committed = File(
        '${root.path}/packages/plugin_sdk/test/fixtures/sdk-packed/unsigned.golpo',
      ).readAsBytesSync();
      final fresh = File('${work.path}/unsigned.golpo').readAsBytesSync();
      expect(fresh, committed);
    });

    test('the installer leaves no staging files behind', () {
      expect(base.listSync(), isEmpty);
    });
  });
}
