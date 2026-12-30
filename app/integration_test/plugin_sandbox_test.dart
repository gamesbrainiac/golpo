// Device journey: the bundled plugins are installed at the first start, and
// one of them answers a call from inside the real sandbox
// (bootstrap-foundation task 7.21).
//
// Real on the device: the app's own assets (signed packages, keys, revocation
// list), signature and hash checks, the installer writing to the app's
// storage, the library database file, the Android Keystore behind the secure
// store, the native QuickJS engine in its worker isolate, TLS and the secure
// HTTP client. Not real: the internet; Open Library's answer is made up and
// comes from a server inside this process (support/plugin_world.dart).
//
// On the host it runs through `app/test/e2e/`, with an in-memory secure store.
@Timeout(Duration(seconds: 90))
library;

import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/platform/storage_root.dart';
import 'package:golpo_core/golpo_core.dart' show PluginMetadataCandidate;
import 'package:golpo_core/library_db_io.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/testing.dart';

import 'support/plugin_world.dart';

const _openLibrary = 'org.golpo.openlibrary';

void main() {
  testWidgets('the bundled plugins are seeded and one answers from the '
      'sandbox', (tester) async {
    await tester.runAsync(() async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      // The mock client of the host's test binding would answer instead.
      HttpOverrides.global = null;
      final dir = Directory.systemTemp.createTempSync('golpo-sandbox-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final https = await HttpsHarness.start();
      addTearDown(https.close);
      serveJson(
        https,
        'https://openlibrary.org/search.json',
        (_) => {
          'numFound': 1,
          'start': 0,
          'docs': [
            {
              'key': '/works/OL99990009W',
              'title': 'The Tablet Test',
              'author_name': ['Nobody Real'],
              'first_publish_year': 2001,
            },
          ],
        },
      );

      final registry = ProviderContainer();
      addTearDown(registry.dispose);
      final database = openLibraryDatabase(
        '${dir.path}/${AppStorageRoot.databaseFileName}',
        features: registry.read(libraryFeatureRegistryProvider),
      );
      addTearDown(database.close);

      Future<PluginHost> launch() async {
        final host = journeyPluginHost(
          database: database,
          root: Directory('${dir.path}/plugins'),
          https: https,
        );
        final handle = await host.start();
        expect(handle, isA<PluginHostReady>(), reason: '$handle');
        return host;
      }

      // The first start installs every plugin the app carries, but for those
      // that only the user installs.
      final first = await launch();
      final seeded = await first.installed.all();
      final carried = {
        for (final p in await first.catalog.packages())
          if (!p.onlyOnRequest) p.id,
      };
      expect(carried, contains(_openLibrary));
      expect(seeded.map((p) => p.pluginId).toSet(), carried);
      expect(seeded.map((p) => p.trust).toSet(), {
        TrustLevel.firstParty,
      }, reason: 'the signatures were checked');
      await first.dispose();

      // After a restart they are still there, and one answers a call.
      final host = await launch();
      addTearDown(host.dispose);
      expect(await host.installed.all(), hasLength(carried.length));
      final result = await host.gateway.lookupMetadata(
        _openLibrary,
        const PluginMetadataQuery(
          title: 'The Tablet Test',
          authors: ['Nobody Real'],
        ),
      );
      expect(
        result,
        isA<GatewaySuccess<List<PluginMetadataCandidate>>>(),
        reason: '$result',
      );
      final found =
          (result as GatewaySuccess<List<PluginMetadataCandidate>>).value;
      expect(
        found.map((c) => c.details.item.title),
        contains('The Tablet Test'),
      );
      expect(https.requestsTo('openlibrary.org'), isNotEmpty);

      // The secure store of this copy of the app keeps and forgets a value.
      final store = journeySecureStore();
      await store.write('e2e.probe', 'made up');
      expect(await store.read('e2e.probe'), 'made up');
      await store.delete('e2e.probe');
      expect(await store.read('e2e.probe'), isNull);
    });
  });
}
