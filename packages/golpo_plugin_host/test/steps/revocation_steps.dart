/// Steps of the revocation scenarios of
/// `features/plugin-management/revocation.feature` (task PLG-513): a real
/// [PluginHost] (the documented startup sequence, the real revocation
/// service, state service, installer and scheduler) over one database and
/// install root that survive restarts ([HostWorld]), in an app that holds the
/// TEST ONLY first-party key and ships revocation lists signed with it (or,
/// for the tampered list, with another TEST ONLY key).
///
/// An app update or a restart is a new host over the same files: it loads
/// the shipped list again. "the app restarts" (real in `storage_steps.dart`)
/// runs the hook stored as `restartApp`, here a restart whose shipped list
/// cannot be read, so only what the first launch stored can apply.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/generator.dart'
    show firstPartyLabel, pinnedLabel, unknownLabel;
import 'package:test/test.dart';

import '../support/host_world.dart';
import '../support/package_signer.dart';
import '../support/test_only_app.dart';
import '../support/zip_builder.dart';

const _id = 'org.example.revoked';
const _version = '1.0.0';

const _source = '''
async function search(q, page) {
  return { items: [{ id: 'a', title: 'T', authors: ['A'], availability: 'free' }] };
}
async function getDetails(id) { return null; }
''';

final class _NoBundledPlugins implements BundledPluginCatalog {
  @override
  Future<List<BundledPluginPackage>> packages() async => const [];

  @override
  Future<Set<String>> reservedIds() async => const {};
}

/// One device: its files survive [launch].
final class _Device {
  _Device(this.world, this.firstParty, this.publisher, this.other);

  static Future<_Device> create() async => _Device(
    await HostWorld.create(),
    await TestSigningKey.fromLabel(firstPartyLabel),
    await TestSigningKey.fromLabel(pinnedLabel),
    await TestSigningKey.fromLabel(unknownLabel),
  );

  final HostWorld world;
  final TestSigningKey firstParty;
  final TestSigningKey publisher;
  final TestSigningKey other;
  PluginHost? host;

  /// Quits the app and starts it again; [shipped] is the shipped
  /// revocation list's bytes (null: unreadable).
  Future<PluginHost> launch(List<int>? shipped) async {
    await host?.dispose();
    final next = host = PluginHost(
      database: world.db,
      root: world.root,
      firstPartyKeys: () async =>
          FirstPartyKeys.parse(await testOnlyKeyBytes(), productBuild: false),
      revocationList: () async => shipped,
      catalog: _NoBundledPlugins(),
      secureStore: world.secureStore,
      signInPresenter: NoSignInPresenter(),
      signInFlavour: SignInFlavour.open,
      appVersion: '1.0.0',
      productBuild: false,
      onProblem: (message, [error, stack]) => world.problems.add(message),
    );
    final handle = await next.start();
    if (handle is! PluginHostReady) throw StateError('Not ready: $handle');
    return next;
  }

  PluginHost get running => host!;

  /// A signed list; revokes version [_version] of [_id] for [reason] when
  /// given.
  Future<Uint8List> list(
    int sequence, {
    String? reason,
    TestSigningKey? signer,
  }) => signRevocationList(
    RevocationList.body(
      sequence: sequence,
      plugins: [
        if (reason != null)
          {
            'pluginId': _id,
            'versions': [_version],
            'reason': reason,
          },
      ],
    ),
    signer ?? firstParty,
  );

  Future<void> install() async {
    final bytes = buildZip(
      await signedPackageEntries(
        publisher,
        overrides: {
          'id': _id,
          'apiVersion': '1.0',
          'version': _version,
          'capabilities': ['search'],
        },
        bundle: utf8.encode(_source),
      ),
    );
    final outcome = await running.install(
      PackageBytesSource(bytes, name: 'p.golpo'),
      consent: (_) async => ConsentDecision.accept,
    );
    expect(outcome, isA<Installed>(), reason: '$outcome');
  }

  Future<void> close() async {
    await host?.dispose();
    await world.close();
  }
}

Future<_Device> _start(ScenarioContext ctx) async {
  final device = await _Device.create();
  addTearDown(device.close);
  ctx['revocationDevice'] = device;
  return device;
}

_Device _device(ScenarioContext ctx) {
  final device = ctx['revocationDevice'];
  if (device is! _Device) throw StateError('No device was started');
  return device;
}

PluginLocked _locked(_Device device) {
  final state = device.running.state.stateOf(_id);
  expect(state, isA<PluginLocked>());
  return state! as PluginLocked;
}

/// The device after its first launch with a list that revokes nothing and
/// the plugin installed.
Future<_Device> _withPlugin(ScenarioContext ctx) async {
  final device = await _start(ctx);
  await device.launch(await device.list(1));
  await device.install();
  expect(device.running.state.stateOf(_id), isA<PluginEnabled>());
  return device;
}

/// Registers the steps.
void registerRevocationSteps(StepRegistry registry) {
  registry
    ..define('an installed plugin that is enabled', (ctx, args) async {
      await _withPlugin(ctx);
    })
    ..define(
      'an app update ships a revocation list marking that version as revoked '
      'for {string}',
      (ctx, args) async {
        final device = _device(ctx);
        await device.launch(await device.list(2, reason: args[0]! as String));
      },
    )
    ..define('the plugin is disabled and its toggle is locked', (
      ctx,
      args,
    ) async {
      final device = _device(ctx);
      final host = device.running;
      _locked(device);
      expect(host.scheduler.pluginIds, isNot(contains(_id)));
      // The toggle: switching on is refused and changes nothing.
      final outcome = await host.state.enable(_id);
      expect(outcome, isA<EnableRefused>());
      expect((outcome as EnableRefused).state, isA<PluginLocked>());
      final result = await host.gateway.search(
        _id,
        const PluginSearchQuery(text: 'ok'),
      );
      expect(
        (result as GatewayFailure<PluginSearchPage>).error.code,
        GatewayErrorCode.disabled,
      );
    })
    ..define("the plugin's disabled reason reads {string}", (ctx, args) {
      expect(_locked(_device(ctx)).message, args[0]);
    })
    ..define('an installed plugin that a revocation list has disabled', (
      ctx,
      args,
    ) async {
      final device = await _withPlugin(ctx);
      await device.launch(await device.list(2, reason: 'malicious behaviour'));
      _locked(device);
      ctx['restartApp'] = () => device.launch(null);
    })
    ..define('the plugin remains disabled', (ctx, args) async {
      final device = _device(ctx);
      final host = device.running;
      expect(
        host.revocation.current.source,
        RevocationSource.lastGood,
        reason: 'only the stored list applies after the restart',
      );
      expect(_locked(device).message, 'Disabled by Golpo: malicious behaviour');
      expect(host.scheduler.pluginIds, isNot(contains(_id)));
      expect(await host.state.enable(_id), isA<EnableRefused>());
    })
    ..define('a last verified revocation list that revokes a plugin', (
      ctx,
      args,
    ) async {
      final device = await _withPlugin(ctx);
      await device.launch(await device.list(2, reason: 'malicious behaviour'));
      _locked(device);
      expect(device.running.revocation.current.list!.sequence, 2);
    })
    ..define(
      'the shipped revocation list fails verification against the first-party '
      'key',
      (ctx, args) async {
        final device = _device(ctx);
        device.world.problems.clear();
        // Newer than the stored list, but signed by a key Golpo does not ship.
        await device.launch(await device.list(3, signer: device.other));
      },
    )
    ..define('the host keeps the last verified list', (ctx, args) {
      final current = _device(ctx).running.revocation.current;
      expect(current.source, RevocationSource.lastGood);
      expect(current.list!.sequence, 2);
      expect(
        current.list!.pluginRevocation(
          _id,
          version: SemanticVersion.tryParse(_version),
        ),
        isNotNull,
      );
    })
    ..define('the failure is reported in the app log', (ctx, args) {
      expect(
        _device(ctx).world.problems,
        contains(
          'Revocation list: ${RevocationListFailure.unknownSigner.name}',
        ),
      );
    })
    ..define('no plugin that the last verified list revokes is loaded', (
      ctx,
      args,
    ) {
      final device = _device(ctx);
      _locked(device);
      expect(device.running.scheduler.pluginIds, isNot(contains(_id)));
    });
}
