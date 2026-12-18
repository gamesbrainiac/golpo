/// Steps of the "Installing a plugin id that is already installed"
/// scenarios (`features/plugin-management/same-id-install.feature`) and of
/// "Newer bundled version after an app update" (`bundled-plugins.feature`)
/// (task PLG-530): the real installer, update path, trust store and bundled
/// seeder ([SameIdRig]) against the loopback fake release server, with TEST
/// ONLY keys.
///
/// The Given steps are generic (they store the rig as `sameIdRig`, the
/// installed id as `sameIdPlugin` and a snapshot of everything it owns as
/// `sameIdBefore`), so the still-deferred scenarios that share "an
/// installed signed plugin" and "a bundled plugin that has stored data"
/// can build on them. The "Unsigned release of a signed plugin" steps are
/// real in `link_update_steps.dart` (task PLG-519).
library;

import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/same_id_rig.dart';

const _id = 'org.librivox.catalog';

/// The domain the newer file-installed version adds.
const _addedDomain = 'analytics.example.com';

SameIdRig _rig(ScenarioContext ctx) {
  final rig = ctx['sameIdRig'];
  if (rig is! SameIdRig) throw StateError('No plugin was installed');
  return rig;
}

Delivery _delivery(ScenarioContext ctx) {
  final d = ctx['sameIdDelivery'];
  if (d is! Delivery) throw StateError('Nothing was delivered');
  return d;
}

Future<SameIdRig> _start(ScenarioContext ctx) async {
  final rig = await SameIdRig.start();
  addTearDown(rig.close);
  ctx
    ..['sameIdRig'] = rig
    ..['sameIdPlugin'] = _id;
  return rig;
}

Future<void> _installedSigned(ScenarioContext ctx, {required bool data}) async {
  final rig = await _start(ctx);
  await rig.installByFile(
    OfferedPackage(rig.publisher, version: '1.2.0', id: _id),
  );
  if (data) await rig.seedData(_id);
  ctx['sameIdBefore'] = await rig.snapshot(_id);
}

Future<void> _deliver(
  ScenarioContext ctx,
  SameIdSource source,
  OfferedPackage Function(SameIdRig rig) package, {
  ConsentDecision consent = ConsentDecision.accept,
}) async {
  final rig = _rig(ctx);
  ctx['sameIdDelivery'] = await rig.deliver(
    source,
    package(rig),
    consent: consent,
  );
}

/// The data lines of a snapshot (key-value rows and secure storage items).
List<String> _data(String snapshot) => [
  for (final line in snapshot.split('\n'))
    if (line.startsWith('kv ') || line.startsWith('golpo.')) line,
];

/// Registers the same-id install steps.
void registerSameIdInstallSteps(StepRegistry registry) {
  registry
    ..define(
      'an installed signed plugin that has stored data',
      (ctx, args) => _installedSigned(ctx, data: true),
    )
    ..define(
      'an installed signed plugin',
      (ctx, args) => _installedSigned(ctx, data: false),
    )
    ..define('a bundled plugin that has stored data', (ctx, args) async {
      final rig = await _start(ctx);
      final first = OfferedPackage(rig.firstParty, version: '1.2.0', id: _id);
      final bytes = await rig.archive(first);
      rig.bundledCatalog.add(
        BundledPluginPackage(
          id: _id,
          version: first.version,
          open: () => Stream.value(bytes),
        ),
      );
      final report = await rig.launch();
      expect(report.of(_id)!.status, BundledSeedStatus.installed);
      await rig.seedData(_id);
      ctx['sameIdBefore'] = await rig.snapshot(_id);
    })
    ..define(
      'the user opens an unsigned package whose id equals that plugin',
      (ctx, args) => _deliver(
        ctx,
        SameIdSource.file,
        (rig) => const OfferedPackage(null, version: '1.3.0', id: _id),
      ),
    )
    ..define(
      'a link install delivers a package signed by a different key for that '
      'plugin id',
      (ctx, args) => _deliver(
        ctx,
        SameIdSource.url,
        (rig) => OfferedPackage(rig.other, version: '1.3.0', id: _id),
      ),
    )
    ..define(
      'a file install delivers a newer version signed by the pinned key',
      (ctx, args) => _deliver(
        ctx,
        SameIdSource.file,
        (rig) => OfferedPackage(
          rig.publisher,
          version: '1.3.0',
          id: _id,
          network: const ['librivox.org', _addedDomain],
        ),
        // The user looks at the sheet and backs out: what was shown is
        // what the scenario checks.
        consent: ConsentDecision.decline,
      ),
    )
    ..define(
      'an app update ships a newer first-party-signed version of that plugin '
      'with the same permissions',
      (ctx, args) async {
        final rig = _rig(ctx);
        final newer = OfferedPackage(rig.firstParty, version: '1.3.0', id: _id);
        final bytes = await rig.archive(newer);
        rig.bundledCatalog
          ..removeWhere((e) => e.id == _id)
          ..add(
            BundledPluginPackage(
              id: _id,
              version: newer.version,
              open: () => Stream.value(bytes),
            ),
          );
      },
    )
    ..define('the app launches after that update', (ctx, args) async {
      final rig = _rig(ctx);
      final asked = <ConsentRequest>[];
      final report = await rig.launch(
        updateConsent: (r) async {
          asked.add(r);
          return ConsentDecision.decline;
        },
      );
      ctx['sameIdDelivery'] = Delivery(report.of(_id)?.outcome, asked);
    })
    ..define('the same-id install is refused with the message {string}', (
      ctx,
      args,
    ) async {
      final delivery = _delivery(ctx);
      final outcome = delivery.outcome;
      expect(outcome, isA<InstallRefused>());
      expect(outcome, isNot(isA<Installed>()));
      expect((outcome! as InstallRefused).userMessage, args[0]! as String);
      expect(delivery.consents, isEmpty, reason: 'nothing is offered');
      final rig = _rig(ctx);
      expect(await rig.snapshot(_id), ctx['sameIdBefore']);
    })
    ..define('the installed plugin and its data are unchanged', (
      ctx,
      args,
    ) async {
      final rig = _rig(ctx);
      final now = await rig.snapshot(_id);
      expect(now, ctx['sameIdBefore']);
      expect(_data(now), isNotEmpty, reason: 'the data is still there');
    })
    ..define(
      'the host shows the package as an update of the installed plugin',
      (ctx, args) async {
        final delivery = _delivery(ctx);
        final request = delivery.consents.single;
        expect(request.pluginId, _id);
        expect(request.version, '1.3.0');
        final update = request.update;
        expect(update, isNotNull, reason: 'shown as an update');
        expect(update!.installedVersion, '1.2.0');
        expect(update.fullConsent, isFalse, reason: 'same publisher');
        // Declined: still the installed version, untouched.
        expect(delivery.outcome, isA<InstallCancelled>());
        expect(await _rig(ctx).snapshot(_id), ctx['sameIdBefore']);
      },
    )
    ..define('the permission changes are listed when there are any', (
      ctx,
      args,
    ) async {
      final diff = _delivery(ctx).consents.single.update!.diff;
      expect(diff.addedNetworkDomains, [_addedDomain]);
      expect(diff.removedNetworkDomains, isEmpty);
      expect(diff.addedCapabilities, isEmpty);
      expect(diff.requiresConsent, isTrue);
    })
    ..define('the newer version replaces the installed one', (ctx, args) async {
      final delivery = _delivery(ctx);
      expect(delivery.outcome, isA<Updated>());
      expect(delivery.consents, isEmpty, reason: 'nothing to approve');
      final record = (await _rig(ctx).installer.installed.byId(_id))!;
      expect(record.version, '1.3.0');
      expect(record.trust, TrustLevel.firstParty);
    })
    ..define("the plugin's data and sign-in are kept", (ctx, args) async {
      final rig = _rig(ctx);
      final before = _data(ctx['sameIdBefore']! as String);
      expect(before, isNotEmpty);
      expect(_data(await rig.snapshot(_id)), before);
      expect(await rig.secure.get(_id, 'token'), 'secret-token-of-$_id');
    });
}
