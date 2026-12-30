// The bundled plugin index and its package are declared by golpo_plugin_host
// and bundled into the app (PLG-505). The packages are written by
// tools/bundle-plugins.sh (REF-209); who signed them, and that their placeholder
// marks are right, is checked in the plugin host's bundled_seeding_test.dart.
import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/flavour/flavour.dart';
import 'package:golpo/platform/plugin_bundled/asset_bundled_catalog.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/testing.dart' show bundledPluginIds;

import '../../support/test_only_app_bundle.dart';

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
    expect(
      index.entries.map((e) => e.id),
      containsAll([
        'org.golpo.librivox',
        'org.golpo.openlibrary',
        'org.golpo.gutenberg',
      ]),
    );
    final packages = await AssetBundledPluginCatalog(
      productBuild: false,
      edition: Flavour.open,
    ).packages();
    expect(packages.map((p) => p.id), index.entries.map((e) => e.id));
    expect(packages.map((p) => p.name), [
      'LibriVox',
      'Open Library',
      'Audnexus',
      'Project Gutenberg',
    ]);
    expect(
      packages.map((p) => p.description),
      index.entries.map((e) => e.description),
    );
    for (final p in packages) {
      final bytes = await _bytes(p);
      expect(bytes, isNotEmpty);
      // A zip archive.
      expect(bytes.sublist(0, 2), [0x50, 0x4b]);
    }
  });

  test('a placeholder package is never listed in a product build', () async {
    Future<List<String>> listed(
      TestOnlyAppBundle bundle, {
      required bool productBuild,
      Flavour edition = Flavour.store,
    }) async => [
      for (final p in await AssetBundledPluginCatalog(
        bundle: bundle,
        productBuild: productBuild,
        edition: edition,
      ).packages())
        p.id,
    ];

    final all = TestOnlyAppBundle();
    expect(await listed(all, productBuild: true), isEmpty);
    expect(await listed(all, productBuild: false), bundledPluginIds);
    // Only the marked one is left out (Project Gutenberg always is).
    final one = TestOnlyAppBundle(
      placeholder: (id) => id == 'org.golpo.openlibrary',
    );
    expect(await listed(one, productBuild: true), ['org.golpo.librivox']);
    expect(await listed(one, productBuild: true, edition: Flavour.open), [
      'org.golpo.librivox',
      'org.golpo.audnexus',
    ]);
  });

  test('a product build reserves the ids of placeholder entries too', () async {
    for (final bundle in [null, TestOnlyAppBundle()]) {
      expect(
        await AssetBundledPluginCatalog(
          bundle: bundle,
          productBuild: true,
        ).reservedIds(),
        {
          'org.golpo.librivox',
          'org.golpo.openlibrary',
          'org.golpo.audnexus',
          'org.golpo.gutenberg',
        },
      );
    }
  });

  test('a missing index is an error the seeder reports', () async {
    await expectLater(
      AssetBundledPluginCatalog(bundle: _EmptyBundle()).packages(),
      throwsA(isA<FlutterError>()),
    );
    // The installer then refuses packages that are not first-party.
    await expectLater(
      AssetBundledPluginCatalog(bundle: _EmptyBundle()).reservedIds(),
      throwsA(isA<FlutterError>()),
    );
  });
}
