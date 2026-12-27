/// Steps of "Ids of the first-party plugins are reserved"
/// (`features/plugin-management/reserved-plugin-ids.feature`; the change
/// `open-store-plugins`, design D6): a real [PluginHost] that offers the
/// bundled plugins, so LibriVox is in the index and not installed. The app
/// holds the TEST ONLY key, which signs the first-party package of the link.
/// "the install is refused with the message {string}" is reused from
/// `release_server_steps.dart` and reads `installOutcome`.
library;

import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/generator.dart' show firstPartyLabel;
import 'package:test/test.dart';

import '../support/fake_release_server.dart';
import '../support/host_world.dart';
import '../support/install_residue.dart';
import '../support/package_signer.dart';
import '../support/test_only_app.dart';
import '../support/zip_builder.dart';
import 'management_update_steps.dart' show firstPartyBadgeLabel;
import 'release_server_steps.dart' show releaseServer;

const _librivox = 'org.golpo.librivox';

HostWorld _world(ScenarioContext ctx) => ctx['reserved.world']! as HostWorld;

List<ConsentRequest> _asked(ScenarioContext ctx) =>
    ctx['reserved.asked']! as List<ConsentRequest>;

/// Installs [source] and declines the consent screen, so what it showed is
/// what the scenario checks.
Future<void> _install(ScenarioContext ctx, InstallSource source) async {
  final asked = ctx['reserved.asked'] = <ConsentRequest>[];
  ctx['installOutcome'] = await _world(ctx).ready.install(
    source,
    consent: (request) async {
      asked.add(request);
      return ConsentDecision.decline;
    },
  );
}

/// Registers the reserved-id steps.
void registerReservedIdSteps(StepRegistry registry) {
  registry
    ..define('LibriVox is bundled with the app and not installed', (
      ctx,
      args,
    ) async {
      final world = await testOnlyWorld();
      addTearDown(world.close);
      world.bundledPlugins = BundledPluginMode.offer;
      expect(await world.launch(), isA<PluginHostReady>());
      expect(await world.catalog.reservedIds(), contains(_librivox));
      expect(await world.installedRows(), isEmpty);
      ctx
        ..['reserved.world'] = world
        ..['reserved.before'] = await InstallState.capture(
          world.root,
          world.db,
        );
    })
    ..define('the user opens an unsigned package whose id is {string}', (
      ctx,
      args,
    ) async {
      final entries = await signedPackageEntries(
        null,
        overrides: {'id': args[0]},
      );
      await _install(
        ctx,
        PackageBytesSource(buildZip(entries), name: 'stranger.golpo'),
      );
    })
    ..define(
      'no consent screen was shown and nothing of that package is stored',
      (ctx, args) async {
        expect(_asked(ctx), isEmpty);
        final world = _world(ctx);
        await expectNoResidue(
          world.root,
          world.db,
          ctx['reserved.before']! as InstallState,
        );
      },
    )
    ..define(
      'the user installs a first-party-signed package with the id {string} '
      'from a link',
      (ctx, args) async {
        const url = 'https://$fakeAssetHost/golpo/librivox.golpo';
        final server = await releaseServer(ctx);
        final entries = await signedPackageEntries(
          await TestSigningKey.fromLabel(firstPartyLabel),
          overrides: {'id': args[0]},
        );
        server.serve(url, buildZip(entries));
        await _install(ctx, UrlPackageSource(url, fetcher: server.fetcher()));
      },
    )
    ..define('the consent screen shows that package with the {string} badge', (
      ctx,
      args,
    ) {
      final request = _asked(ctx).single;
      expect(request.pluginId, _librivox);
      expect(request.sourceKind, InstallSourceKind.url);
      expect(request.trust, TrustLevel.firstParty);
      expect(firstPartyBadgeLabel(), args[0]);
      expect(request.requiresRiskAcknowledgement, isFalse);
    });
}
