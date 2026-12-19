/// Steps of the link-update scenarios of
/// `features/plugin-management/link-updates.feature` and
/// `unsigned-release.feature` (tasks PLG-518, PLG-519): the real
/// update path and update checker ([LinkUpdateRig]) against the fake release
/// server, a fake clock and a fake connectivity.
///
/// The "taps Update" and result steps are generic: they read what the
/// scenario's Given and When steps stored (`linkRig`, `linkAddress`,
/// `linkSigner`, `linkOutcome`, `linkConsents`), so the still-deferred
/// scenarios that share their phrases (`updates.feature`) can reuse them.
library;

import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/link_update_rig.dart';
import '../support/management_rig.dart';
import '../support/package_signer.dart';
import '../support/same_id_rig.dart';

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
    ..define(
      'an unsigned plugin installed from the repository {string} at version '
      '{string}',
      (ctx, args) async {
        // "taps Update" follows directly: Update is only offered when the
        // repository has a newer release, so the repository publishes the
        // next minor version, unsigned like the installed one.
        await _installed(
          ctx,
          args[0]! as String,
          args[1]! as String,
          signed: false,
        );
        await _serve(ctx, _nextMinor(args[1]! as String));
      },
    )
    ..define("the fake release server's latest release is unsigned", (
      ctx,
      args,
    ) async {
      final installed = ctx['linkInstalledVersion']! as String;
      await _serve(ctx, _nextMinor(installed), useInstalledSigner: false);
    })
    ..define('the full consent request is shown again with the warning '
        '{string}', (ctx, args) {
      final request = _lastConsent(ctx);
      final update = request.update;
      if (update == null) throw StateError('A fresh install was shown');
      expect(update.fullConsent, isTrue);
      expect(UpdateConsentDetails.sameAuthorWarning, args[0]);
      // Nothing changes until the user accepts.
      expect(ctx['linkOutcome'], isA<InstallCancelled>());
    })
    ..define('the risk tick is required', (ctx, args) {
      expect(_lastConsent(ctx).requiresRiskAcknowledgement, isTrue);
    })
    ..define('the installed version keeps running', (ctx, args) async {
      expect(ctx['linkOutcome'], isNot(isA<Updated>()));
      await _expectUnchanged(ctx);
      expect((await _rig(ctx).current()).enabled, isTrue);
    })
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
      final rig = ctx['mgmtRig'];
      if (rig is ManagementRig) {
        // The plugin runs in a real scheduler (task PLG-513).
        await _expectOldVersionRuns(rig);
        return;
      }
      await _expectUnchanged(ctx);
    })
    ..define('the installed version is unchanged', (ctx, args) async {
      final sameId = ctx['sameIdRig'];
      if (sameId is SameIdRig) {
        // A file install of the same id (task PLG-513): the record, the
        // files, the pin and the data are exactly as before.
        final id = ctx['sameIdPlugin']! as String;
        expect(
          (await sameId.installer.installed.byId(id))!.version,
          ctx['installedVersion'] ?? '1.2.0',
        );
        expect(await sameId.snapshot(id), ctx['sameIdBefore']);
        return;
      }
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

/// The installed plugin of a [ManagementRig] is the old version, enabled,
/// registered and answering.
Future<void> _expectOldVersionRuns(ManagementRig rig) async {
  const id = 'org.example.managed';
  expect((await rig.installed.byId(id))!.version, '1.2.0');
  expect(rig.state.stateOf(id), isA<PluginEnabled>());
  expect(rig.scheduler.pluginIds, contains(id));
  final result = await rig.gateway.search(
    id,
    const PluginSearchQuery(text: 'ok'),
  );
  expect(
    (result as GatewaySuccess<PluginSearchPage>).value.items.single.id,
    'v1.2.0',
  );
}

/// What the last consent request showed.
ConsentRequest _lastConsent(ScenarioContext ctx) {
  final consents = ctx['linkConsents'];
  if (consents is RecordedConsent && consents.requests.isNotEmpty) {
    return consents.requests.last;
  }
  // A fresh install through the shared install steps (manifest link,
  // task PLG-526) records its requests as a list.
  final asked = ctx['consentRequests'];
  if (consents == null && asked is List<ConsentRequest> && asked.isNotEmpty) {
    return asked.last;
  }
  throw StateError('No consent request was shown');
}

/// [version] (`major.minor.patch`) with the minor part raised by one.
String _nextMinor(String version) {
  final parts = version.split('.');
  return '${parts[0]}.${int.parse(parts[1]) + 1}.0';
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
