// The bundled plugin index and its package are declared by golpo_plugin_host
// and bundled into the app (PLG-505). The one package is a TEST ONLY
// placeholder until add-reference-plugins supplies real ones.
import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/plugin_bundled/asset_bundled_catalog.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// A bundle without any asset.
final class _EmptyBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) =>
      throw FlutterError('Unable to load asset: "$key".');
}

Future<Uint8List> _bytes(BundledPluginPackage p) async =>
    Uint8List.fromList([for (final chunk in await p.open().toList()) ...chunk]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the app bundle carries the index and every package it lists, '
      'readable by the host', () async {
    final data = await rootBundle.load(bundledIndexAssetKey);
    final index = BundledPluginIndex.parse(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
    expect(index.entries, isNotEmpty);
    // The only entry is the TEST ONLY placeholder (see the index).
    expect(index.entries.every((e) => e.placeholder), isTrue);

    final packages = await AssetBundledPluginCatalog(productBuild: false)
        .packages();
    expect(packages.map((p) => p.id), index.entries.map((e) => e.id));
    for (final p in packages) {
      final bytes = await _bytes(p);
      expect(bytes, isNotEmpty);
      // A zip archive.
      expect(bytes.sublist(0, 2), [0x50, 0x4b]);
    }
  });

  test('a placeholder package is never listed in a product build', () async {
    expect(
      await AssetBundledPluginCatalog(productBuild: true).packages(),
      isEmpty,
    );
  });

  test('a missing index is an error the seeder reports', () async {
    await expectLater(
      AssetBundledPluginCatalog(bundle: _EmptyBundle()).packages(),
      throwsA(isA<FlutterError>()),
    );
  });
}
