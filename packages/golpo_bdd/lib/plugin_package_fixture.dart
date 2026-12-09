/// The valid-manifest builder shared by the plugin package tests (task
/// PLG-101, completed by PLG-109).
///
/// [PluginPackageFixture.valid] is the one baseline manifest every plugin
/// package test starts from; [withManifest] overrides or removes fields and
/// [manifestJson] returns the result. Building and signing whole archives is
/// done by `tools/plugin-fixtures/` (package `plugin_fixtures`), which uses
/// this class for the manifest. The stub methods of PLG-101 (`withBundle`,
/// `signedWith`, `tampered`, `buildArchive`, `buildUnpacked`) and the
/// `PackageTamper` enum were retired in PLG-109: nothing called them, and
/// `plugin_fixtures` depends on this package, so they could not delegate to it.
library;

/// Builds the manifest of `.golpo` package fixtures for tests.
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
}
