/// A package packed by the plugin SDK is accepted by the app's real installer
/// pipeline with the right trust (task REF-109 of add-reference-plugins; design
/// D4: "the SDK packs packages that golpo_plugin_host's installer validates").
///
/// `packages/plugin_sdk/test/fixtures/sdk-packed/` holds `unsigned.golpo` and
/// `signed.golpo`, written by the SDK's `golpo-plugin pack` and `sign` from the
/// sources next to them, the second signed with the TEST ONLY first-party
/// fixture key (the SDK test "is current" fails when they are stale). Both are
/// run through [ArchiveReader] and [PackageVerifier] exactly as the installer
/// does. Tampered copies of the signed archive are built here from its staged
/// files and must be rejected with the expected codes. The other direction
/// (the SDK accepts what the Dart generator writes and rejects the hostile
/// corpus with the same codes) is in `packages/plugin_sdk/test/pack.test.ts`.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/fixture_set.dart';
import '../support/zip_builder.dart';

Directory _sampleDir() {
  var dir = Directory.current.absolute;
  while (true) {
    final candidate = Directory(
      '${dir.path}/packages/plugin_sdk/test/fixtures/sdk-packed',
    );
    if (candidate.existsSync()) return candidate;
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError(
        'packages/plugin_sdk/test/fixtures/sdk-packed not found',
      );
    }
    dir = parent;
  }
}

/// The key id of the TEST ONLY first-party fixture key.
const _firstPartyKeyId = 'ed25519:7x9BFvdpmnyzXl-z2mS35NvLYY2j8mvVdLGpidwtB7w';

void main() {
  final fixtures = FixtureSet.read();
  final sample = _sampleDir();

  late Directory tmp;
  late Directory base;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('sdk_packed_sample_test_');
    base = Directory('${tmp.path}/staging')..createSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<PipelineResult> install(File archive) =>
      runPipeline(archive, base, fixtures.keyring);

  /// The signed sample's files with [edit] applied, written as a new archive.
  Future<File> tampered(
    void Function(Map<String, Uint8List> files) edit, {
    String name = 'tampered.golpo',
  }) async {
    final staged = await ArchiveReader(stagingBase: base)
        .readFile(File('${sample.path}/signed.golpo'));
    final files = {
      for (final f in staged.files) f.name: File(f.path).readAsBytesSync(),
    };
    await staged.discard();
    edit(files);
    final archive = File('${tmp.path}/$name')
      ..writeAsBytesSync(
        buildZip([for (final e in files.entries) ZipEntry(e.key, e.value)]),
      );
    return archive;
  }

  test('the installer accepts the SDK-packed signed archive as first-party, '
      'with its icon', () async {
    final result = await install(File('${sample.path}/signed.golpo'));
    expect(
      result.rejected,
      isNull,
      reason: 'rejected: ${result.rejected?.errors.join(', ')}',
    );
    final verified = result.verified!;
    expect(trustName(verified.trust), 'first-party');
    expect(verified.trust.publisherKey!.keyId, _firstPartyKeyId);
    expect(verified.manifest.id, 'org.example.sdkpacked');
    expect(verified.manifest.keyId, _firstPartyKeyId);
    expect(verified.staged.icon, isNotNull);
    expect(verified.hashes.icon, isNotNull);
    await verified.staged.discard();
    expect(base.listSync(), isEmpty);
  });

  test(
    'the installer accepts the SDK-packed unsigned archive as unsigned',
    () async {
      final result = await install(File('${sample.path}/unsigned.golpo'));
      expect(
        result.rejected,
        isNull,
        reason: 'rejected: ${result.rejected?.errors.join(', ')}',
      );
      expect(trustName(result.verified!.trust), 'unsigned');
      expect(result.verified!.staged.signature, isNull);
      await result.verified!.staged.discard();
    },
  );

  test('both archives are plain zips with stored entries', () {
    for (final name in ['signed.golpo', 'unsigned.golpo']) {
      final bytes = File('${sample.path}/$name').readAsBytesSync();
      final data = ByteData.sublistView(bytes);
      expect(data.getUint32(0, Endian.little), 0x04034b50, reason: name);
      expect(data.getUint16(8, Endian.little), 0, reason: '$name: stored');
    }
  });

  test('a changed byte of the bundle is package.hash-mismatch', () async {
    final archive = await tampered((files) {
      final bundle = Uint8List.fromList(files['plugin.js']!);
      bundle[bundle.length - 1] ^= 1;
      files['plugin.js'] = bundle;
    });
    final result = await install(archive);
    expect(result.code, PackageErrorCode.packageHashMismatch);
    expect(base.listSync(), isEmpty);
  });

  test('a changed manifest breaks the signature', () async {
    final archive = await tampered((files) {
      final text = String.fromCharCodes(files['manifest.json']!);
      final changed = text.replaceFirst('"1.0.0"', '"1.0.1"');
      expect(changed, isNot(text));
      files['manifest.json'] = Uint8List.fromList(changed.codeUnits);
    });
    final result = await install(archive);
    expect(result.code, PackageErrorCode.packageBadSignature);
  });

  test(
    'a stripped signature is package.bad-signature, never unsigned',
    () async {
      final archive = await tampered((files) => files.remove('signature'));
      final result = await install(archive);
      expect(result.code, PackageErrorCode.packageBadSignature);
    },
  );

  test('a changed signature is package.bad-signature', () async {
    final archive = await tampered((files) {
      final signature = Uint8List.fromList(files['signature']!);
      // Flip a bit inside the base64url `sig` value, keeping the JSON valid.
      final at = String.fromCharCodes(signature).lastIndexOf('"') - 5;
      signature[at] = signature[at] == 0x41 ? 0x42 : 0x41;
      files['signature'] = signature;
    });
    final result = await install(archive);
    expect(result.code, PackageErrorCode.packageBadSignature);
  });
}
