// A finished build never lists Project Gutenberg, even when its package is in
// the app and its entry is not a placeholder (open-store-plugins task 6.4).
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/plugin_bundled/asset_bundled_catalog.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

const _ids = [
  'org.golpo.librivox',
  'org.golpo.openlibrary',
  'org.golpo.gutenberg',
];

/// An app whose index lists all three as properly signed.
final class _SignedBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async => key == bundledIndexAssetKey
      ? ByteData.sublistView(
          utf8.encode(
            jsonEncode({
              'format': bundledIndexFormat,
              'version': bundledIndexVersion,
              'plugins': [
                for (final id in _ids)
                  {
                    'id': id,
                    'version': '1.0.0',
                    'name': id,
                    'description': 'A plugin.',
                    'file': '$id.golpo',
                    'placeholder': false,
                  },
              ],
            }),
          ),
        )
      : ByteData(0);
}

void main() {
  test(
    'only a development build lists it; its id is reserved in both',
    () async {
      for (final product in [true, false]) {
        final catalog = AssetBundledPluginCatalog(
          bundle: _SignedBundle(),
          productBuild: product,
        );
        expect(
          (await catalog.packages()).map((p) => p.id),
          product ? _ids.take(2) : _ids,
        );
        expect(await catalog.reservedIds(), {
          ..._ids,
          ...openEditionOnlyPluginIds,
        });
      }
    },
  );
}
