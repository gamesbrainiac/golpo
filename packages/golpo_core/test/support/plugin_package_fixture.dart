/// Fixture builder stub for `.golpo` plugin packages (task PLG-101).
///
/// Intended use in plugin-package tests and steps:
///
/// ```dart
/// final bytes = await PluginPackageFixture.valid()
///     .withManifest({'id': 'LibriVox Catalog'}) // override or add fields
///     .withBundle('globalThis.plugin = {};')    // hashed into the manifest
///     .signedWith(testKey)                      // omit for an unsigned package
///     .tampered(PackageTamper.bundleByte)       // optional corruption
///     .buildArchive();
/// ```
///
/// [buildUnpacked] returns the same content as a file-name to bytes map for the
/// unpacked form. Every method throws [UnimplementedError] until the fixture
/// generator of `tools/plugin-fixtures/` (task 1.9) backs it.
library;

import 'dart:typed_data';

/// Ways a built package can be corrupted after signing.
enum PackageTamper {
  /// Flip one byte of the bundle.
  bundleByte,

  /// Edit the manifest after it was signed.
  manifestAfterSigning,

  /// Reorder manifest keys without changing values.
  reorderManifestKeys,

  /// Repeat the `id` key with a different value.
  duplicateManifestKey,

  /// Add an entry such as `lib/native.so` or `../../manifest.json`.
  extraEntry,
}

/// Builds `.golpo` package fixtures for tests.
class PluginPackageFixture {
  PluginPackageFixture.valid() : _manifest = _validManifest();

  PluginPackageFixture._(this._manifest);

  final Map<String, Object?> _manifest;

  static Map<String, Object?> _validManifest() => {
    'id': 'org.librivox.catalog',
    'name': 'LibriVox Catalog',
    'version': '1.2.0',
    'author': {'name': 'LibriVox', 'url': 'https://librivox.org'},
    'description': 'Search LibriVox.',
    'apiVersion': '1.0',
    'capabilities': ['search'],
    'permissions': {
      'network': ['librivox.org'],
      'secureStorage': true,
    },
    'bundle': {'file': 'plugin.js', 'sha256': 'a' * 64},
  };

  /// The manifest as a JSON object (a copy).
  Map<String, Object?> manifestJson() => _copy(_manifest);

  static Map<String, Object?> _copy(Map<String, Object?> map) => {
    for (final e in map.entries)
      e.key: switch (e.value) {
        final Map<String, Object?> m => _copy(m),
        final List<Object?> l => [...l],
        final v => v,
      },
  };

  /// Overrides or adds manifest fields; a `null` value removes the field.
  PluginPackageFixture withManifest(Map<String, Object?> fields) {
    final next = _copy(_manifest);
    for (final e in fields.entries) {
      if (e.value == null) {
        next.remove(e.key);
      } else {
        next[e.key] = e.value;
      }
    }
    return PluginPackageFixture._(next);
  }

  /// Sets the JavaScript bundle source; `bundle.sha256` follows it.
  PluginPackageFixture withBundle(String source) =>
      throw UnimplementedError('PluginPackageFixture.withBundle');

  /// Signs the canonical manifest with the named test key.
  PluginPackageFixture signedWith(String keyId) =>
      throw UnimplementedError('PluginPackageFixture.signedWith');

  /// Applies a corruption after signing.
  PluginPackageFixture tampered(PackageTamper tamper, {String? entry}) =>
      throw UnimplementedError('PluginPackageFixture.tampered');

  /// The package as archive bytes.
  Future<Uint8List> buildArchive() =>
      throw UnimplementedError('PluginPackageFixture.buildArchive');

  /// The package as unpacked files keyed by file name.
  Future<Map<String, Uint8List>> buildUnpacked() =>
      throw UnimplementedError('PluginPackageFixture.buildUnpacked');
}
