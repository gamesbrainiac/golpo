/// The bundled first-party plugin catalog over the app's asset bundle
/// (PLG-505; design "Bundled plugins"). The plugin host package is pure Dart
/// and cannot read Flutter assets, so this adapter reads the index
/// (`BundledPluginIndex`, asset `bundledIndexAssetKey`) and the packages it
/// lists, which sit beside it in `app/assets/plugins/` (written by
/// `tools/bundle-plugins.sh`).
///
/// A release build has the files of `app/release_plugins/` there instead
/// (docs/first-party-key.md).
///
/// Adding a reference plugin is a data change: bundle it. Entries signed with
/// the TEST ONLY placeholder first-party key are marked `placeholder`: this
/// adapter never lists a placeholder in a product build
/// (release builds set `dart.vm.product`), the same guard `FirstPartyKeys`
/// applies to the placeholder key (docs/first-party-key.md). Nor does it list
/// a plugin that no finished version has (`neverReleasedPluginIds`), nor, in
/// the store edition, one that only the open edition has
/// (`openEditionOnlyPluginIds`; its package is not in a store build either).
library;

import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/services.dart';
import 'package:golpo/flavour/flavour.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// [BundledPluginCatalog] reading the index and packages from [bundle]
/// (default: the root bundle).
final class AssetBundledPluginCatalog implements BundledPluginCatalog {
  AssetBundledPluginCatalog({
    AssetBundle? bundle,
    bool? productBuild,
    Flavour edition = golpoFlavour,
  }) : _bundle = bundle ?? rootBundle,
       _productBuild = productBuild ?? kReleaseMode,
       _openEdition = edition == Flavour.open;

  final AssetBundle _bundle;
  final bool _productBuild;
  final bool _openEdition;

  Future<BundledPluginIndex> _index() async {
    final data = await _bundle.load(bundledIndexAssetKey);
    return BundledPluginIndex.parse(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
  }

  /// Every id of the index and of the fixed rules: a build that leaves a
  /// plugin out of [packages] still reserves its id.
  @override
  Future<Set<String>> reservedIds() async => (await _index()).ids;

  @override
  Future<List<BundledPluginPackage>> packages() async {
    final index = await _index();
    final base = bundledIndexAssetKey.substring(
      0,
      bundledIndexAssetKey.lastIndexOf('/') + 1,
    );
    return [
      for (final entry in index.offeredEntries(
        productBuild: _productBuild,
        openEdition: _openEdition,
      ))
        BundledPluginPackage(
          id: entry.id,
          version: entry.version,
          name: entry.name,
          description: entry.description,
          open: () => _read('$base${entry.file}'),
        ),
    ];
  }

  Stream<List<int>> _read(String key) async* {
    final data = await _bundle.load(key);
    yield data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }
}
