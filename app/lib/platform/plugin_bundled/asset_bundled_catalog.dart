/// The bundled first-party plugin catalog over the app's asset bundle
/// (PLG-505; design "Bundled plugins"). The plugin host package is pure Dart
/// and cannot read Flutter assets, so this adapter reads the index
/// (`BundledPluginIndex`, asset `bundledIndexAssetKey`) and the packages it
/// lists, which sit beside it under `packages/golpo_plugin_host/assets/bundled/`.
///
/// Adding the real reference plugins is a data change: list them in the
/// index and add their `.golpo` files. The one entry today is a TEST ONLY
/// fixture marked `placeholder`: this adapter never lists a placeholder in a
/// product build (release builds set `dart.vm.product`), the same guard
/// `FirstPartyKeys` applies to the placeholder key (docs/first-party-key.md).
library;

import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/services.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// [BundledPluginCatalog] reading the index and packages from [bundle]
/// (default: the root bundle).
final class AssetBundledPluginCatalog implements BundledPluginCatalog {
  AssetBundledPluginCatalog({AssetBundle? bundle, bool? productBuild})
    : _bundle = bundle ?? rootBundle,
      _productBuild = productBuild ?? kReleaseMode;

  final AssetBundle _bundle;
  final bool _productBuild;

  @override
  Future<List<BundledPluginPackage>> packages() async {
    final data = await _bundle.load(bundledIndexAssetKey);
    final index = BundledPluginIndex.parse(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
    final base = bundledIndexAssetKey.substring(
      0,
      bundledIndexAssetKey.lastIndexOf('/') + 1,
    );
    return [
      for (final entry in index.entries)
        if (!(entry.placeholder && _productBuild))
          BundledPluginPackage(
            id: entry.id,
            version: entry.version,
            open: () => _read('$base${entry.file}'),
          ),
    ];
  }

  Stream<List<int>> _read(String key) async* {
    final data = await _bundle.load(key);
    yield data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }
}
