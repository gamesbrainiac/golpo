/// Steps of the update, trust, App Store-safe and bundled-plugin scenarios of
/// `features/plugin-management/` (task PLG-513): the real installer, update
/// path, trust store, bundled seeder, remover and plugin host.
///
/// Updates and trust run on [SameIdRig] (stored as `sameIdRig`, with the
/// installed id as `sameIdPlugin`, the delivery as `sameIdDelivery` and a
/// snapshot of everything the plugin owns as `sameIdBefore`, the keys of
/// `same_id_install_steps.dart`); "Update adds a domain" runs on
/// [ManagementRig], whose plugin is running in a real scheduler. The
/// bundled first launch runs a real [PluginHost] over the app's bundled
/// packages ([HostWorld]).
///
/// The labels "Golpo" and "New: can contact ..." are app UI text; the
/// steps check what the host reports (the trust level, the permission diff)
/// and, for "Golpo", that the app's own text file spells the label.
library;

import 'dart:async';
import 'dart:io';

import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/host_world.dart';
import '../support/link_update_rig.dart' show RecordedConsent;
import '../support/management_rig.dart';
import '../support/package_signer.dart';
import '../support/same_id_rig.dart';
import 'management_lifecycle_steps.dart';
import 'release_server_steps.dart' show releaseServer;
import 'store_safe_steps.dart' show attemptInstall;

const _id = 'org.librivox.catalog';
const _managedId = 'org.example.managed';

SameIdRig _same(ScenarioContext ctx) {
  final rig = ctx['sameIdRig'];
  if (rig is! SameIdRig) throw StateError('No plugin was installed');
  return rig;
}

Delivery _delivery(ScenarioContext ctx) {
  final d = ctx['sameIdDelivery'];
  if (d is! Delivery) throw StateError('Nothing was delivered');
  return d;
}

Future<void> _deliverFile(
  ScenarioContext ctx,
  TestSigningKey? Function(SameIdRig rig) signer, {
  String version = '1.3.0',
  List<String> network = const ['librivox.org'],
}) async {
  final rig = _same(ctx);
  final delivery = await rig.deliver(
    SameIdSource.file,
    OfferedPackage(signer(rig), version: version, id: _id, network: network),
  );
  ctx
    ..['sameIdDelivery'] = delivery
    ..['linkOutcome'] = delivery.outcome;
}

/// The text of an app file, read from disk (the suite runs from the package
/// or the repository root).
String _appFile(String relative) {
  final file = [File('../../app/$relative'), File('app/$relative')].firstWhere(
    (f) => f.existsSync(),
    orElse: () => throw StateError('app/$relative not found'),
  );
  return file.readAsStringSync();
}

/// The label the plugin list shows on a first-party plugin.
String firstPartyBadgeLabel() {
  final match = RegExp(r"const trustBadgeFirstParty = '([^']+)'")
      .firstMatch(_appFile('lib/features/plugins/list/plugin_list_text.dart'));
  if (match == null) throw StateError('The first-party badge label is gone');
  return match.group(1)!;
}

/// Rejects every attempt to open an HTTP client, and counts it.
final class _Offline extends HttpOverrides {
  _Offline(this.attempts);
  final List<String> attempts;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    attempts.add('HttpClient');
    throw StateError('The device is offline: no HttpClient may be created');
  }
}

final class _Catalog implements BundledPluginCatalog {
  _Catalog(this._packages);
  final List<BundledPluginPackage> _packages;

  @override
  Future<List<BundledPluginPackage>> packages() async => [..._packages];

  @override
  Future<Set<String>> reservedIds() async => {for (final p in _packages) p.id};
}

/// Registers the steps.
void registerManagementUpdateSteps(StepRegistry registry) {
  _registerUpdates(registry);
  _registerTrust(registry);
  _registerSafeMode(registry);
  _registerBundled(registry);
}

void _registerUpdates(StepRegistry registry) {
  registry
    ..define('an installed signed plugin at version {string}', (
      ctx,
      args,
    ) async {
      final rig = await SameIdRig.start();
      addTearDown(rig.close);
      ctx
        ..['sameIdRig'] = rig
        ..['sameIdPlugin'] = _id;
      await rig.installByFile(
        OfferedPackage(rig.publisher, version: args[0]! as String, id: _id),
      );
      ctx['sameIdBefore'] = await rig.snapshot(_id);
      ctx['installedVersion'] = args[0];
    })
    ..define(
      'an update from the pinned key keeps the same capabilities and domains',
      (ctx, args) => _deliverFile(ctx, (rig) => rig.publisher),
    )
    ..define('the update can be applied with a single confirmation and no '
        'permission step', (ctx, args) async {
      final delivery = _delivery(ctx);
      final request = delivery.consents.single;
      final update = request.update;
      expect(update, isNotNull, reason: 'shown as an update');
      expect(update!.diff.requiresConsent, isFalse);
      expect(update.diff.isEmpty, isTrue, reason: 'no permission changed');
      expect(update.fullConsent, isFalse);
      expect(delivery.outcome, isA<Updated>());
      expect((delivery.outcome! as Updated).consentAsked, isTrue);
      final record = (await _same(ctx).installer.installed.byId(_id))!;
      expect(record.version, '1.3.0');
    })
    ..define('an update with the same id is signed by a different publisher '
        'key without a valid rotation statement', (ctx, args) async {
      // The update path itself (the user tapped Update on an update from the
      // plugin's source), whose refusal says "This update is ...".
      final rig = _same(ctx);
      final consents = <ConsentRequest>[];
      final outcome = await rig.updater.update(
        _id,
        await rig.sourceFor(
          SameIdSource.file,
          OfferedPackage(rig.other, version: '1.3.0', id: _id),
        ),
        consent: (request) async {
          consents.add(request);
          return ConsentDecision.decline;
        },
        trigger: UpdateTrigger.updateCheck,
      );
      ctx
        ..['sameIdDelivery'] = Delivery(outcome, consents)
        ..['linkOutcome'] = outcome;
    })
    ..define('an update package has the version {string}', (ctx, args) {
      return _deliverFile(
        ctx,
        (rig) => rig.publisher,
        version: args[0]! as String,
      );
    })
    ..define('the update is refused as a downgrade', (ctx, args) {
      final delivery = _delivery(ctx);
      final outcome = delivery.outcome;
      expect(outcome, isA<UpdateRefused>());
      expect((outcome! as UpdateRefused).reason, UpdateRefusal.downgrade);
      expect(delivery.consents, isEmpty, reason: 'nothing is offered');
    })
    ..define('an installed signed plugin that is running', (ctx, args) async {
      final rig = await startManagementRig(ctx);
      await rig.install(_managedId, version: '1.2.0');
      final result = await rig.gateway.search(
        _managedId,
        const PluginSearchQuery(text: 'ok'),
      );
      expect(
        (result as GatewaySuccess<PluginSearchPage>).value.items.single.id,
        'v1.2.0',
      );
    })
    ..define('an update adds the network domain {string}', (ctx, args) async {
      final rig = managementRig(ctx);
      final consents = RecordedConsent();
      // The user does not approve anything shown: the consent hook only
      // records what was asked, so the update waits.
      ctx
        ..['linkConsents'] = consents
        ..['linkOutcome'] = await rig.installer.install(
          PackageBytesSource(
            await rig.package(
              _managedId,
              version: '1.3.0',
              network: ['*.mockstore.test', args[0]! as String],
              api: args[0] == anyHostPermission ? '1.3' : '1.0',
            ),
            name: '$_managedId.golpo',
          ),
          consent: consents.decline,
        );
    });
  registry
    ..define(
      'an installed signed plugin at version {string} that may contact any '
      'website',
      (ctx, args) async {
        final rig = await SameIdRig.start();
        addTearDown(rig.close);
        ctx
          ..['sameIdRig'] = rig
          ..['sameIdPlugin'] = _id;
        await rig.installByFile(
          OfferedPackage(
            rig.publisher,
            version: args[0]! as String,
            id: _id,
            network: const [anyHostPermission],
          ),
        );
      },
    )
    ..define('an update from the pinned key replaces any website with '
        '{string}', (ctx, args) {
      return _deliverFile(
        ctx,
        (rig) => rig.publisher,
        network: [args[0]! as String],
      );
    })
    ..define(
      'the update is applied with a single confirmation and lists the lost '
      'access only',
      (ctx, args) async {
        final delivery = _delivery(ctx);
        final update = delivery.consents.single.update!;
        expect(update.diff.requiresConsent, isFalse);
        expect(update.diff.addedNetworkDomains, isEmpty);
        expect(update.diff.removedNetworkDomains, [anyHostPermission]);
        expect(update.fullConsent, isFalse);
        expect(delivery.outcome, isA<Updated>());
      },
    )
    ..define('the permission change says the plugin can contact any website', (
      ctx,
      args,
    ) {
      final consents = ctx['linkConsents']! as RecordedConsent;
      final diff = consents.requests.last.update!.diff;
      expect(diff.requiresConsent, isTrue);
      expect(diff.addedNetworkDomains, [anyHostPermission]);
      // The words the update screen shows for that entry.
      expect(
        _appFile('lib/features/plugins/detail/plugin_detail_text.dart'),
        contains("const anyWebsiteLine = 'Can contact any website';"),
      );
    });
}

void _registerTrust(StepRegistry registry) {
  Future<void> offer(
    ScenarioContext ctx,
    TestSigningKey Function(SameIdRig rig) signer,
  ) async {
    final rig = await SameIdRig.start();
    addTearDown(rig.close);
    ctx
      ..['sameIdRig'] = rig
      ..['sameIdPlugin'] = _id
      ..['offeredPackage'] = OfferedPackage(
        signer(rig),
        version: '1.0.0',
        id: _id,
      );
  }

  registry
    ..define(
      'a package signed by the Golpo first-party key',
      (ctx, args) => offer(ctx, (rig) => rig.firstParty),
    )
    ..define(
      'a package signed by a publisher key that is not the first-party key',
      (ctx, args) => offer(ctx, (rig) => rig.other),
    )
    ..define('the host classifies the package trust', (ctx, args) async {
      final rig = _same(ctx);
      final offered = ctx['offeredPackage']! as OfferedPackage;
      ctx['sameIdDelivery'] = await rig.deliver(SameIdSource.file, offered);
    })
    ..define('the trust level is first-party with the label {string}', (
      ctx,
      args,
    ) async {
      final delivery = _delivery(ctx);
      expect(delivery.consents.single.trust, TrustLevel.firstParty);
      expect(delivery.outcome, isA<Installed>());
      final record = (await _same(ctx).installer.installed.byId(_id))!;
      expect(record.trust, TrustLevel.firstParty);
      expect(firstPartyBadgeLabel(), args[0]);
    })
    ..define('the trust level is unverified with the warning', (
      ctx,
      args,
    ) async {
      final delivery = _delivery(ctx);
      final request = delivery.consents.single;
      expect(request.trust, TrustLevel.unverified);
      expect(request.isUnverified, isTrue);
      expect(request.requiresRiskAcknowledgement, isTrue);
      expect(ConsentRequest.unverifiedWarning, startsWith('Unverified plugin'));
      expect(delivery.outcome, isA<Installed>());
      final record = (await _same(ctx).installer.installed.byId(_id))!;
      expect(record.trust, TrustLevel.unverified);
    })
    ..define(
      'the publisher key is pinned for later updates of that plugin id',
      (ctx, args) async {
        final rig = _same(ctx);
        final pin = await rig.trustStore.pinFor(_id);
        expect(pin, isNotNull);
        expect(pin!.key, rig.other.key);
        expect(pin.trust, TrustLevel.unverified);
      },
    );
}

void _registerSafeMode(StepRegistry registry) {
  registry
    ..define('a plugin package file is shared to the app', (ctx, args) async {
      final server = await releaseServer(ctx);
      await attemptInstall(
        ctx,
        PackageBytesSource(
          server.package('unsigned-minimal'),
          name: 'shared.golpo',
        ),
        storeSafe: ctx['storeSafe'] == true,
      );
    })
    ..define('the install is declined with the message {string}', (ctx, args) {
      final outcome = ctx['installOutcome'];
      if (outcome is! InstallRefused || outcome.userMessage != args[0]) {
        throw StateError('Expected the refusal ${args[0]}, got $outcome');
      }
      expect(outcome, isA<SourceNotAllowed>());
    })
    ..define('the device is online', (ctx, args) {
      ctx['deviceOffline'] = false;
    })
    ..define('no request is made to any plugin directory or package host', (
      ctx,
      args,
    ) async {
      final server = await releaseServer(ctx);
      expect(ctx['entryPointOutcomes'], isNotNull, reason: 'sources resolved');
      expect(server.requests, isEmpty);
      expect(server.harness.resolver.lookups, isEmpty);
    });
}

void _registerBundled(StepRegistry registry) {
  registry
    ..define('a fresh app install with no stored plugins', (ctx, args) async {
      final world = await HostWorld.create();
      addTearDown(world.close);
      ctx['hostWorld'] = world;
      expect(await world.installedRows(), isEmpty);
    })
    ..define('the app launches for the first time', (ctx, args) async {
      final world = ctx['hostWorld'];
      if (world is! HostWorld) throw StateError('No fresh install');
      final attempts = <String>[];
      ctx['httpAttempts'] = attempts;
      final launch = world.launch;
      ctx['launchHandle'] = ctx['deviceOffline'] == true
          ? await HttpOverrides.runWithHttpOverrides(launch, _Offline(attempts))
          : await launch();
    })
    ..define(
      'the registry lists the bundled first-party plugins as installed and '
      'enabled',
      (ctx, args) async {
        final world = ctx['hostWorld']! as HostWorld;
        final handle = ctx['launchHandle'];
        expect(handle, isA<PluginHostReady>(), reason: '$handle');
        final host = (handle! as PluginHostReady).host;
        final bundled = [
          for (final p in await FolderBundledCatalog.app().packages()) p.id,
        ];
        expect(bundled, isNotEmpty);
        expect(
          (await world.installedRows()).map((p) => p.pluginId),
          unorderedEquals(bundled),
        );
        for (final id in bundled) {
          expect(host.state.stateOf(id), isA<PluginEnabled>(), reason: id);
          expect((await host.installed.byId(id))!.enabled, isTrue, reason: id);
          expect(host.scheduler.pluginIds, contains(id));
        }
        expect(ctx['httpAttempts'], isEmpty, reason: 'no network was used');
        expect((handle as PluginHostReady).seeding!.problems, isEmpty);
      },
    )
    ..define('each bundled plugin has the first-party trust level labelled '
        '{string}', (ctx, args) async {
      final world = ctx['hostWorld']! as HostWorld;
      final rows = await world.installedRows();
      expect(rows, isNotEmpty);
      for (final p in rows) {
        expect(p.trust, TrustLevel.firstParty, reason: p.pluginId);
        expect(p.sourceKind, InstallSourceKind.bundled, reason: p.pluginId);
      }
      expect(firstPartyBadgeLabel(), args[0]);
    })
    ..define('the user removes that bundled plugin', (ctx, args) async {
      final rig = _same(ctx);
      final secrets = InMemorySecretRegistry();
      final logs = PluginLogStore(rig.db, secrets: secrets);
      addTearDown(logs.dispose);
      final scheduler = PluginScheduler();
      addTearDown(scheduler.dispose);
      final remover = PluginRemover(
        db: rig.db,
        root: rig.link.scratch,
        trustStore: rig.trustStore,
        scheduler: scheduler,
        wipes: standardWipes(
          secureStorage: rig.secure,
          storage: rig.storage,
          cookies: PluginCookieStore(rig.db, secrets: secrets),
          settings: LibraryPluginSettingsStore(
            rig.db,
            declarations: (_) => null,
          ),
          logs: logs,
        ),
      );
      final outcome = await remover.remove(_id);
      expect(outcome, isA<Removed>(), reason: '$outcome');
      expect(await rig.installer.installed.byId(_id), isNull);
    })
    ..define('the user restores the built-in plugins', (ctx, args) async {
      final rig = _same(ctx);
      final report = await BundledPluginSeeder(
        installer: rig.installer,
        catalog: _Catalog(rig.bundledCatalog),
        store: BundledSeedStore(rig.db),
      ).restoreBuiltIns();
      ctx['restoreReport'] = report;
    })
    ..define('the bundled version is installed again', (ctx, args) async {
      final report = ctx['restoreReport'];
      if (report is! BundledSeedReport) throw StateError('Nothing restored');
      expect(report.of(_id)!.status, BundledSeedStatus.installed);
      final rig = _same(ctx);
      final record = (await rig.installer.installed.byId(_id))!;
      expect(record.version, '1.2.0');
      expect(record.sourceKind, InstallSourceKind.bundled);
      expect(record.trust, TrustLevel.firstParty);
      expect(
        await rig.installer.installed.checkFiles(record, rig.installer.layout),
        isA<InstalledFilesIntact>(),
      );
    })
    ..define('the restored plugin has fresh, empty data', (ctx, args) async {
      final rig = _same(ctx);
      final before = ctx['sameIdBefore']! as String;
      expect(
        before.split('\n').where((l) => l.startsWith('kv ')),
        isNotEmpty,
        reason: 'the plugin had data before it was removed',
      );
      final now = await rig.snapshot(_id);
      expect(
        now
            .split('\n')
            .where((l) => l.startsWith('kv ') || l.startsWith('golpo.')),
        isEmpty,
      );
      expect(rig.keychain.items, isEmpty);
      expect(await rig.storage.keys(_id), isEmpty);
    });
}
