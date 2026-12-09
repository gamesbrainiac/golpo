/// Well-formed package archives for tests, built on the zip test writer.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/dart.dart';
import 'package:golpo_bdd/plugin_package_fixture.dart';

import 'zip_builder.dart';

/// Default bundle source.
const bundleSource = 'globalThis.plugin = { search() { return []; } };\n';

/// A tiny valid PNG signature plus an IHDR-sized tail (content is not
/// decoded by the archive reader, only its magic bytes).
final Uint8List pngIcon = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
  ...List<int>.filled(64, 7),
]);

/// A detached signature file (format of design D9; not verified here).
final Uint8List signatureBytes = utf8.encode(
  jsonEncode({'keyId': 'test-key', 'alg': 'ed25519', 'sig': 'AAAA'}),
);

String sha256Hex(List<int> bytes) => const DartSha256()
    .hashSync(bytes)
    .bytes
    .map((b) => b.toRadixString(16).padLeft(2, '0'))
    .join();

/// The manifest bytes of a package whose bundle is [bundle] (named
/// [bundleName]) with an optional icon.
Uint8List manifestBytes({
  String bundleName = 'plugin.js',
  List<int>? bundle,
  String? iconName,
  List<int>? icon,
  Map<String, Object?> overrides = const {},
}) {
  final manifest = PluginPackageFixture.valid().withManifest({
    'bundle': {
      'file': bundleName,
      'sha256': sha256Hex(bundle ?? utf8.encode(bundleSource)),
    },
    if (iconName != null)
      'icon': {'file': iconName, 'sha256': sha256Hex(icon ?? pngIcon)},
    ...overrides,
  }).manifestJson();
  return utf8.encode(jsonEncode(manifest));
}

/// The entries of a well-formed package: manifest, bundle and optionally
/// icon and signature.
List<ZipEntry> packageEntries({
  bool withIcon = true,
  bool withSignature = true,
  List<int>? bundle,
  String bundleName = 'plugin.js',
  int method = 8,
}) {
  final bundleBytes = bundle ?? utf8.encode(bundleSource);
  return [
    ZipEntry(
      'manifest.json',
      manifestBytes(
        bundleName: bundleName,
        bundle: bundleBytes,
        iconName: withIcon ? 'icon.png' : null,
      ),
      method: method,
    ),
    ZipEntry(bundleName, bundleBytes, method: method),
    if (withIcon) ZipEntry('icon.png', pngIcon, method: method),
    if (withSignature) ZipEntry('signature', signatureBytes, method: method),
  ];
}

/// Recursive listing of [dir] (relative paths with sizes), for "nothing was
/// written here" assertions.
Map<String, int> snapshot(Directory dir) {
  final out = <String, int>{};
  for (final e in dir.listSync(recursive: true, followLinks: false)) {
    final rel = e.path.substring(dir.path.length);
    out[rel] = e is File ? e.lengthSync() : -1;
  }
  return out;
}
