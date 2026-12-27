/// Steps of "A fresh install inherits no stored secrets"
/// (`features/plugin-management/leftover-secrets.feature`; the change
/// `open-store-plugins`, design D6): a real [PluginHost] on a device whose
/// keychain outlived the app. Values are placeholders, never a real key.
library;

import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/host_world.dart';
import '../support/package_signer.dart';
import '../support/zip_builder.dart';

const _token = 'token';
const _setting = 'apiKey';
const _leftover = 'TEST-ONLY-leftover-key';

HostWorld _world(ScenarioContext ctx) => ctx['leftover.world']! as HostWorld;

/// Registers the leftover-secret steps.
void registerLeftoverSecretsSteps(StepRegistry registry) {
  registry
    ..define(
      'the platform keychain still holds a key of {string} from a deleted '
      'installation of the app',
      (ctx, args) async {
        final id = args[0]! as String;
        final world = await HostWorld.create();
        addTearDown(world.close);
        // A new installation: an empty database, but an old keychain. Both
        // kinds of key a plugin can have.
        world.secureStore
          ..seed(securePluginItemKey(id, _token), _leftover)
          ..seed(secretSettingItemKey(id, _setting), _leftover);
        ctx['leftover.world'] = world;
        expect(await world.launch(), isA<PluginHostReady>());
      },
    )
    ..define('the user installs a plugin with the id {string}', (
      ctx,
      args,
    ) async {
      final entries = await signedPackageEntries(
        null,
        overrides: {
          'id': args[0],
          'apiVersion': '1.1',
          'permissions': {
            'network': ['example.org'],
            'secureStorage': true,
          },
          'settings': [
            {
              'key': _setting,
              'label': 'API key',
              'type': 'secret',
              'default': '',
            },
          ],
        },
      );
      final outcome = await _world(ctx).ready.install(
        PackageBytesSource(buildZip(entries), name: 'store.golpo'),
        consent: (_) async => ConsentDecision.accept,
      );
      expect(outcome, isA<Installed>());
    })
    ..define('the plugin {string} finds no stored key', (ctx, args) async {
      final id = args[0]! as String;
      final world = _world(ctx);
      // What the plugin's own calls read (the plugin host test proves the
      // same from plugin code).
      final secure = PluginSecureStorageService(
        store: world.secureStore,
        secrets: InMemorySecretRegistry(),
      );
      expect(await secure.get(id, _token), isNull);
      expect(await world.ready.secretSettings.read(id, _setting), isNull);
      expect(world.secureStore.items.values, isNot(contains(_leftover)));
    });
}
