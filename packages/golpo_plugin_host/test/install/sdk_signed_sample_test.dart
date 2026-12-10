/// A package signed by the plugin SDK is accepted by the app (task REF-108 of
/// add-reference-plugins; design D4: "the SDK packs packages that
/// golpo_plugin_host's installer validates").
///
/// `packages/plugin_sdk/test/fixtures/sdk-signed/` holds `manifest.json`,
/// `plugin.js` and `signature` written by the SDK's `golpo-plugin sign` with
/// the TEST ONLY "unknown publisher" fixture key (the SDK test "SDK-signed
/// sample is current" fails when they are stale). Its manifest is deliberately
/// not canonical (tabs, member order, escapes, numbers spelled several ways),
/// so it verifies only if the SDK signed the same RFC 8785 bytes the host
/// computes. The other direction (the SDK reproduces the Dart generator's
/// signatures byte for byte) is in `packages/plugin_sdk/test/sign.test.ts`.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/fixture_set.dart';
import '../support/zip_builder.dart';

Directory _sampleDir() {
  var dir = Directory.current.absolute;
  while (true) {
    final candidate = Directory(
      '${dir.path}/packages/plugin_sdk/test/fixtures/sdk-signed',
    );
    if (candidate.existsSync()) return candidate;
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError(
        'packages/plugin_sdk/test/fixtures/sdk-signed not found',
      );
    }
    dir = parent;
  }
}

void main() {
  final fixtures = FixtureSet.read();
  final sample = _sampleDir();
  Uint8List read(String name) => File('${sample.path}/$name').readAsBytesSync();

  late Directory tmp;
  late Directory base;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('sdk_signed_sample_test_');
    base = Directory('${tmp.path}/staging')..createSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<PipelineResult> install(List<int> manifest) {
    final archive = File('${tmp.path}/sample.golpo')
      ..writeAsBytesSync(
        buildZip([
          ZipEntry('manifest.json', manifest),
          ZipEntry('plugin.js', read('plugin.js')),
          ZipEntry('signature', read('signature')),
        ]),
      );
    return runPipeline(archive, base, fixtures.keyring);
  }

  test(
    'the installer accepts the SDK-signed package as signed by its key',
    () async {
      final result = await install(read('manifest.json'));
      expect(
        result.rejected,
        isNull,
        reason: 'rejected: ${result.rejected?.errors.join(', ')}',
      );
      final verified = result.verified!;
      expect(trustName(verified.trust), 'publisher-signed-unknown');
      expect(
        verified.trust.publisherKey!.keyId,
        'ed25519:VpTSE6v2WMviQ5guhqhC6jZOvR-NF__NIoTrPU33aKk',
      );
      await verified.staged.discard();
    },
  );

  test('the manifest is not canonical, so canonicalisation is exercised', () {
    final bytes = read('manifest.json');
    final canonical = canonicalJson(decodeStrictJson(bytes));
    expect(canonical, isNot(bytes));
  });

  test('a changed value breaks the SDK signature', () async {
    final text = utf8.decode(read('manifest.json'));
    final changed = text.replaceFirst('"1.0.0"', '"1.0.1"');
    expect(changed, isNot(text));
    final result = await install(utf8.encode(changed));
    expect(result.code, PackageErrorCode.packageBadSignature);
    expect(base.listSync(), isEmpty);
  });
}
