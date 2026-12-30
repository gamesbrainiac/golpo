// The fixed rule that no finished version of Golpo has Project Gutenberg
// (open-store-plugins task 6.4, design D14), at run time: a bundle that holds
// the package, properly signed and not marked as a placeholder, in both
// editions.
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';

import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/testing.dart';
import 'package:test/test.dart';

const _gutenberg = 'org.golpo.gutenberg';
const _released = ['org.golpo.librivox', 'org.golpo.openlibrary'];

BundledPluginIndex _index(List<String> ids, {bool placeholder = false}) =>
    BundledPluginIndex.parse(
      utf8.encode(
        jsonEncode({
          'format': bundledIndexFormat,
          'version': bundledIndexVersion,
          'plugins': [
            for (final id in ids)
              {
                'id': id,
                'version': '1.0.0',
                'name': id,
                'description': 'A plugin.',
                'file': '$id.golpo',
                'placeholder': placeholder,
              },
          ],
        }),
      ),
    );

void main() {
  test('the rule names Project Gutenberg', () {
    expect(neverReleasedPluginIds, {_gutenberg});
  });

  test('a product build lists neither it nor a placeholder; a development '
      'build lists both', () {
    final index = _index([..._released, _gutenberg]);
    Iterable<String> listed(BundledPluginIndex i, {required bool product}) => i
        .offeredEntries(productBuild: product, openEdition: true)
        .map((e) => e.id);

    expect(listed(index, product: true), _released);
    expect(listed(index, product: false), [..._released, _gutenberg]);
    final marked = _index(_released, placeholder: true);
    expect(listed(marked, product: true), isEmpty);
    expect(listed(marked, product: false), _released);
  });

  test('its id stays reserved in a finished version that does not hold it', () {
    expect(_index(_released).ids, {
      ..._released,
      _gutenberg,
      ...openEditionOnlyPluginIds,
    });
  });

  for (final mode in BundledPluginMode.values) {
    test('a finished build that ${mode.name}s its plugins neither installs, '
        'offers nor restores it', () async {
      final world = await HostWorld.create();
      addTearDown(world.close);
      world
        ..bundledPlugins = mode
        ..catalog = FolderBundledCatalog.finishedApp();
      final ready = await world.launch() as PluginHostReady;

      expect(ready.seeding!.problems, isEmpty);
      expect(ready.seeding!.results.map((r) => r.pluginId), _released);
      final restored = await world.ready.restoreBuiltIns();
      expect(restored.results.map((r) => r.pluginId), _released);
      final asked = await world.ready.installOffered(
        _gutenberg,
        consent: (_) async => ConsentDecision.accept,
      );
      expect(asked.status, BundledSeedStatus.notBundled);
      expect(
        (await world.installedRows()).map((p) => p.pluginId).toSet(),
        mode == BundledPluginMode.seed ? _released.toSet() : isEmpty,
      );
    });
  }
}
