/// The app as it is while it holds the TEST ONLY first-party key, whatever
/// key the real app ships (add-reference-plugins task 2.12): the key file,
/// the revocation list and the bundled plugins, all for that one key.
///
/// A test that signs a first-party package itself, or that needs a release
/// build to refuse the development key, starts from [testOnlyWorld]. A test
/// about the files the app ships starts from [HostWorld.create], which reads
/// those files, and signs nothing with the TEST ONLY key.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/generator.dart' show firstPartyLabel;

import 'host_world.dart';
import 'package_signer.dart';

Future<TestSigningKey> _testKey() => TestSigningKey.fromLabel(firstPartyLabel);

/// A `first_party_keys.json` that holds the TEST ONLY first-party key.
Future<Uint8List> testOnlyKeyBytes() async => utf8.encode(
  jsonEncode({
    'format': firstPartyKeysFormat,
    'version': firstPartyKeysVersion,
    'keys': [(await _testKey()).keyId],
  }),
);

/// A revocation list that withdraws nothing, signed with the TEST ONLY key.
Future<Uint8List> testOnlyRevocationBytes() async =>
    signRevocationList(RevocationList.body(sequence: 1), await _testKey());

/// The bundled plugins of the app, each signed again with the TEST ONLY key:
/// the same manifest (but for the key id), code and icon.
final class TestOnlyBundledCatalog implements BundledPluginCatalog {
  TestOnlyBundledCatalog({this.openEdition = false});

  /// Whether to list what only the open edition has too.
  final bool openEdition;

  static Future<List<BundledPluginPackage>>? _signed;

  @override
  Future<List<BundledPluginPackage>> packages() async => [
    for (final p in await (_signed ??= _signAll()))
      if (openEdition || !openEditionOnlyPluginIds.contains(p.id)) p,
  ];

  @override
  Future<Set<String>> reservedIds() => FolderBundledCatalog.app().reservedIds();

  static Future<List<BundledPluginPackage>> _signAll() async {
    final key = await _testKey();
    final all = FolderBundledCatalog.app(openEdition: true);
    return [for (final p in await all.packages()) await _signAgain(p, key)];
  }

  static Future<BundledPluginPackage> _signAgain(
    BundledPluginPackage package,
    TestSigningKey key,
  ) async {
    final bytes = await signPackageAgain(package.open(), key);
    return BundledPluginPackage(
      id: package.id,
      version: package.version,
      name: package.name,
      description: package.description,
      open: () => Stream.value(bytes),
    );
  }
}

/// The key id whose signature on [package] verifies. Throws when the package
/// has no signature or a wrong one.
Future<String> signerOf(BundledPluginPackage package) async {
  final base = Directory.systemTemp.createTempSync('golpo-signer-of-');
  try {
    final staged = await ArchiveReader(stagingBase: base)
        .readStream(package.open());
    final verified = await PackageVerifier(keyring: InMemoryKeyring(const []))
        .verify(staged);
    return verified.trust.publisherKey!.keyId;
  } finally {
    base.deleteSync(recursive: true);
  }
}

/// A fresh device ([HostWorld.create]) with an app that holds the TEST ONLY
/// key; the key loader refuses it in a [HostWorld.productBuild], as the app's
/// does.
Future<HostWorld> testOnlyWorld() async {
  final keyFile = await testOnlyKeyBytes();
  final revocations = await testOnlyRevocationBytes();
  final world = await HostWorld.create();
  return world
    ..keys = (() async =>
        FirstPartyKeys.parse(keyFile, productBuild: world.productBuild))
    ..revocationList = (() => revocations)
    ..catalog = TestOnlyBundledCatalog();
}
