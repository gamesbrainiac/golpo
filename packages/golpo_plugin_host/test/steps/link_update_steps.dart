/// Steps of the link-update scenarios of
/// `features/plugin-management/link-updates.feature` (task PLG-518): the real
/// update path and update checker ([LinkUpdateRig]) against the fake release
/// server, a fake clock and a fake connectivity.
///
/// The "taps Update" and result steps are generic: they read what the
/// scenario's Given and When steps stored (`linkRig`, `linkAddress`,
/// `linkSigner`, `linkOutcome`, `linkConsents`), so the still-deferred
/// scenarios that share their phrases (PLG-519, `updates.feature`) can reuse
/// them.
library;

import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/link_update_rig.dart';
import '../support/package_signer.dart';

LinkUpdateRig _rig(ScenarioContext ctx) {
  final rig = ctx['linkRig'];
  if (rig is! LinkUpdateRig) throw StateError('No plugin was installed');
  return rig;
}

String _address(ScenarioContext ctx) => ctx['linkAddress']! as String;

TestSigningKey? _signer(ScenarioContext ctx) =>
    ctx['linkSigner'] as TestSigningKey?;

Future<void> _installed(
  ScenarioContext ctx,
  String address,
  String version, {
  required bool signed,
}) async {
  final rig = await LinkUpdateRig.start();
  addTearDown(rig.close);
  final signer = signed ? rig.publisher : null;
  await rig.installFromRepository(address, version: version, signer: signer);
  ctx
    ..['linkRig'] = rig
    ..['linkAddress'] = address
    ..['linkSigner'] = signer
    ..['linkInstalledVersion'] = version;
}

Future<void> _serve(
  ScenarioContext ctx,
  String version, {
  List<String> network = const ['librivox.org'],
  TestSigningKey? signedBy,
  bool useInstalledSigner = true,
}) async {
  final rig = _rig(ctx);
  final signer = useInstalledSigner ? _signer(ctx) : signedBy;
  rig.serveRelease(
    _address(ctx),
    version,
    await rig.package(signer, version: version, network: network),
  );
}

/// Registers the link-update steps.
void registerLinkUpdateSteps(StepRegistry registry) {
  registry
    ..define(
      'a plugin installed from the repository {string} at version {string}',
      (ctx, args) => _installed(
        ctx,
        args[0]! as String,
        args[1]! as String,
        signed: false,
      ),
    )
    ..define(
      'a signed plugin installed from the repository {string} at version '
      '{string}',
      (ctx, args) =>
          _installed(ctx, args[0]! as String, args[1]! as String, signed: true),
    )
    ..define(
      "the fake release server's latest release of that repository contains "
      'version {string}',
      (ctx, args) => _serve(ctx, args[0]! as String),
    )
    ..define(
      "the fake release server's latest release of that repository adds the "
      'network domain {string}',
      (ctx, args) =>
          _serve(ctx, '1.3.0', network: ['librivox.org', args[0]! as String]),
    )
    ..define(
      "the fake release server's latest release is signed by a different "
      'publisher key without a valid rotation statement',
      (ctx, args) async => _serve(
        ctx,
        '1.3.0',
        useInstalledSigner: false,
        signedBy: _rig(ctx).other,
      ),
    )
    ..define('the host checks that plugin for updates', (ctx, args) async {
      ctx['linkCheck'] = await _rig(ctx).checker.check(linkPluginId);
    })
    ..define('the plugin is reported as having an update available', (
      ctx,
      args,
    ) {
      final result = ctx['linkCheck'];
      expect(result, isA<UpdateAvailable>());
      expect((result! as UpdateAvailable).pluginId, linkPluginId);
    })
    ..define('the installed version is still {string}', (ctx, args) async {
      expect((await _rig(ctx).current()).version, args[0]);
    })
    ..define('the user taps Update', (ctx, args) async {
      final consents = RecordedConsent();
      ctx['linkConsents'] = consents;
      // The user does not approve anything shown: the consent hook only
      // records what was asked.
      ctx['linkOutcome'] = await _rig(ctx).checker
          .applyUpdate(linkPluginId, consent: consents.decline);
    })
    ..define('the permission change lists {string}', (ctx, args) {
      final consents = ctx['linkConsents'];
      if (consents is! RecordedConsent || consents.requests.isEmpty) {
        throw StateError('No permission change was shown');
      }
      final update = consents.requests.last.update;
      if (update == null) throw StateError('A fresh install was shown');
      final lines = [
        for (final domain in update.diff.addedNetworkDomains)
          'New: can contact $domain',
      ];
      expect(lines, contains(args[0]));
    })
    ..define('the old version keeps running until the update is approved', (
      ctx,
      args,
    ) async {
      expect(ctx['linkOutcome'], isA<InstallCancelled>());
      await _expectUnchanged(ctx);
    })
    ..define('the installed version is unchanged', (ctx, args) async {
      await _expectUnchanged(ctx);
    })
    ..define('the update is refused with the message {string}', (ctx, args) {
      final outcome = ctx['linkOutcome'];
      if (outcome is! UpdateRefused) {
        throw StateError('Expected a refused update, got $outcome');
      }
      expect(outcome.userMessage, args[0]);
    })
    ..define('the user turns off {string} for that plugin', (ctx, args) async {
      expect(args[0], 'Check for updates');
      final changed = await _rig(ctx).installed
          .setUpdateChecks(linkPluginId, enabled: false);
      expect(changed, isTrue);
    })
    ..define('the host runs its update checks', (ctx, args) async {
      final rig = _rig(ctx);
      ctx['linkRequestsBefore'] = rig.server.requests.length;
      ctx['linkChecks'] = await rig.checker.checkAll();
    })
    ..define("no request is made to the plugin's update source", (ctx, args) {
      final rig = _rig(ctx);
      expect(rig.server.requests.length, ctx['linkRequestsBefore']);
      final results = ctx['linkChecks']! as List<UpdateCheckResult>;
      expect(results.single, isA<CheckSkipped>());
    });
}

/// The installed version is the one the scenario installed, its files are
/// in place and no other version was placed.
Future<void> _expectUnchanged(ScenarioContext ctx) async {
  final rig = _rig(ctx);
  final version = ctx['linkInstalledVersion']! as String;
  expect((await rig.current()).version, version);
  final layout = rig.updater.installer.layout;
  expect(layout.versionDir(linkPluginId, version).existsSync(), isTrue);
  expect(layout.pluginDir(linkPluginId).listSync(), hasLength(1));
}
