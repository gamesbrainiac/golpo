/// Steps of the enable/disable, removal, API-version and install-source
/// scenarios of `features/plugin-management/` (task PLG-513): the real
/// updater, installer, state service, scheduler, gateway, account service
/// and remover through [ManagementRig], with every per-plugin store real.
///
/// A scenario's plugin is `org.example.managed`; the rig is stored as
/// `mgmtRig`. The install steps record `installOutcome`, `staged` (always
/// null: the installer owns staging) and `leftovers` (what remains under the
/// installer's `staging/` and `plugins/`), which the generic "the install is
/// refused with the message {string}" and "nothing is staged" steps read.
///
/// "the device is offline" (real in `signature_steps.dart`) sets
/// `deviceOffline`; the removal step reads it and makes the rig's host
/// requests fail, so the plugin's remote sign-out fails as it would offline.
library;

import 'dart:async';
import 'dart:io';

import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/install_residue.dart';
import '../support/management_rig.dart';

const _id = 'org.example.managed';

/// Starts a rig for the scenario (closed at its end).
Future<ManagementRig> startManagementRig(ScenarioContext ctx) async {
  final rig = await ManagementRig.start();
  addTearDown(rig.close);
  ctx['mgmtRig'] = rig;
  return rig;
}

/// The scenario's rig.
ManagementRig managementRig(ScenarioContext ctx) {
  final rig = ctx['mgmtRig'];
  if (rig is! ManagementRig) throw StateError('No plugin host was started');
  return rig;
}

T _get<T>(ScenarioContext ctx, String key, String what) {
  final value = ctx[key];
  if (value is! T) throw StateError('$what: nothing recorded yet');
  return value;
}

/// The label the plugin list shows for a plugin that needs an update, read
/// from the app's own text file (the label is app UI text, not host code).
String _needsUpdateLabel() {
  final file =
      [
        File('../../app/lib/features/plugins/list/plugin_list_text.dart'),
        File('app/lib/features/plugins/list/plugin_list_text.dart'),
      ].firstWhere(
        (f) => f.existsSync(),
        orElse: () => throw StateError('plugin_list_text.dart not found'),
      );
  final text = file.readAsStringSync();
  if (!text.contains("'Needs update'")) {
    throw StateError('The app no longer labels the state "Needs update"');
  }
  return 'Needs update';
}

/// Records an install of [source] on the rig: outcome, no staged package,
/// and what the installer left under its staging and plugin directories.
Future<void> _install(
  ScenarioContext ctx,
  ManagementRig rig,
  InstallSource source,
) async {
  final consents = <ConsentRequest>[];
  final outcome = await rig.installer.install(
    source,
    consent: (request) async {
      consents.add(request);
      return ConsentDecision.decline;
    },
  );
  ctx
    ..['installOutcome'] = outcome
    ..['consentRequests'] = consents
    ..['staged'] = null
    ..['leftovers'] = rig.installResidue();
}

/// Registers the steps.
void registerManagementLifecycleSteps(StepRegistry registry) {
  _registerEnableDisable(registry);
  _registerRemoval(registry);
  _registerApiVersion(registry);
  _registerInstallSources(registry);
}

void _registerEnableDisable(StepRegistry registry) {
  registry
    ..define('an enabled plugin with a search in flight', (ctx, args) async {
      final rig = await startManagementRig(ctx);
      await rig.install(_id);
      expect(rig.state.stateOf(_id), isA<PluginEnabled>());
      rig.dispatcher.hold = true;
      final call = rig.gateway.search(
        _id,
        const PluginSearchQuery(text: 'wait'),
      );
      // The plugin's first host request is parked: the call is in flight.
      ctx['inFlightRequest'] = await rig.dispatcher.waitFor(_id);
      ctx['inFlightCall'] = call;
    })
    ..define('the user switches the plugin off', (ctx, args) async {
      final outcome = await managementRig(ctx).state.disable(_id);
      expect(outcome, isA<Disabled>());
      ctx['switchOutcome'] = outcome;
    })
    ..define('the in-flight call is cancelled', (ctx, args) async {
      final rig = managementRig(ctx);
      final call = _get<Future<GatewayResult<PluginSearchPage>>>(
        ctx,
        'inFlightCall',
        'No search in flight',
      );
      final result = await call;
      expect(result, isA<GatewayFailure<PluginSearchPage>>());
      expect(
        (result as GatewayFailure<PluginSearchPage>).error.code,
        GatewayErrorCode.disabled,
      );
      final request = _get<HostRequest>(ctx, 'inFlightRequest', 'No request');
      expect(request.cancellation.isCancelled, isTrue);
      expect(rig.scheduler.pluginIds, isNot(contains(_id)));
    })
    ..define('the plugin receives no further calls', (ctx, args) async {
      final rig = managementRig(ctx);
      final before = rig.dispatcher.of(_id).length;
      final result = await rig.gateway.search(
        _id,
        const PluginSearchQuery(text: 'ok'),
      );
      expect(
        (result as GatewayFailure<PluginSearchPage>).error.code,
        GatewayErrorCode.disabled,
      );
      expect(rig.dispatcher.of(_id), hasLength(before));
      expect(rig.scheduler.stateOf(_id), isNull);
    })
    ..define('a signed-in account plugin that the user has switched off', (
      ctx,
      args,
    ) async {
      final rig = await startManagementRig(ctx);
      await rig.install(_id);
      await rig.seed(_id);
      final account = await rig.signIn(_id);
      expect(account.state, PluginAccountState.signedIn);
      expect(await rig.state.disable(_id), isA<Disabled>());
      ctx
        ..['accountBefore'] = await rig.accounts.account(_id)
        ..['keychainBefore'] = rig.keychain.items;
    })
    ..define('the user switches the plugin back on', (ctx, args) async {
      final outcome = await managementRig(ctx).state.enable(_id);
      expect(outcome, isA<Enabled>());
    })
    ..define("the plugin's account status is unchanged", (ctx, args) async {
      final rig = managementRig(ctx);
      expect(await rig.accounts.account(_id), ctx['accountBefore']);
      expect(rig.keychain.items, ctx['keychainBefore']);
      expect((await rig.leftovers(_id)), contains('keychain'));
    })
    ..define('no new sign-in is required', (ctx, args) async {
      final rig = managementRig(ctx);
      expect(rig.state.stateOf(_id), isA<PluginEnabled>());
      // The plugin itself still reports the account as signed in.
      final account = await rig.signIn(_id);
      expect(account.state, PluginAccountState.signedIn);
      expect(rig.keychain.items, ctx['keychainBefore']);
    });
}

void _registerRemoval(StepRegistry registry) {
  Future<void> removePlugin(ScenarioContext ctx) async {
    final rig = managementRig(ctx);
    rig.dispatcher.offline = ctx['deviceOffline'] == true;
    ctx['removeOutcome'] = await rig.remove(_id);
  }

  Removed removed(ScenarioContext ctx) {
    final outcome = ctx['removeOutcome'];
    if (outcome is! Removed) throw StateError('Not removed cleanly: $outcome');
    return outcome;
  }

  registry
    ..define(
      'a signed-in account plugin with keychain, storage, cookie and log '
      'entries',
      (ctx, args) async {
        final rig = await startManagementRig(ctx);
        await rig.install(_id);
        await rig.seed(_id);
        await rig.signIn(_id);
        expect(
          await rig.leftovers(_id),
          containsAll(['storage', 'keychain', 'cookies', 'logs']),
        );
      },
    )
    ..define('a signed-in account plugin', (ctx, args) async {
      final rig = await startManagementRig(ctx);
      await rig.install(_id);
      await rig.seed(_id);
      final account = await rig.signIn(_id);
      expect(account.state, PluginAccountState.signedIn);
    })
    ..define('a plugin with two downloaded books', (ctx, args) async {
      final rig = await startManagementRig(ctx);
      await rig.install(_id);
      await rig.seed(_id);
      await rig.addBooks(_id);
      ctx['libraryBefore'] = await rig.libraryTables();
      expect((ctx['libraryBefore']! as Map)['items'], contains('book-2'));
    })
    ..define(
      'the user confirms removal of the plugin',
      (ctx, args) => removePlugin(ctx),
    )
    ..define(
      'no keychain entry, storage entry, cookie or log for that plugin id '
      'remains',
      (ctx, args) async {
        final rig = managementRig(ctx);
        removed(ctx);
        expect(await rig.leftovers(_id), isEmpty);
        expect(await rig.kvRows(_id), 0);
        expect(rig.keychain.items, isEmpty);
        await expectNoTraceOf(rig.root, rig.db, _id);
        expect(rig.state.stateOf(_id), isNull);
      },
    )
    ..define('both books remain playable in the library', (ctx, args) async {
      final rig = managementRig(ctx);
      removed(ctx);
      expect(await rig.libraryTables(), ctx['libraryBefore']);
      final parts = await rig.db.select(rig.db.bookParts).get();
      expect(parts.map((p) => p.bookId), unorderedEquals(['book-1', 'book-2']));
      expect(parts.map((p) => p.relativePath), everyElement(endsWith('.mp3')));
      expect(rig.keychain.items, {
        'golpo.book.book-1.key': 'content-key-bytes',
      });
      expect(await rig.leftovers(_id), isEmpty);
    })
    ..define('the local data is wiped', (ctx, args) async {
      final rig = managementRig(ctx);
      removed(ctx);
      expect(await rig.leftovers(_id), isEmpty);
      expect(rig.keychain.items, isEmpty);
      await expectNoTraceOf(rig.root, rig.db, _id);
    })
    ..define('the user is told that the store session could not be signed out '
        'remotely', (ctx, args) {
      // The report the app shows the warning from.
      final report = removed(ctx).report;
      expect(report.signOut, RemoteSignOut.failed);
      expect(report.signOut.remoteSessionMayRemain, isTrue);
      expect(report.failedSteps, isEmpty);
    });
}

void _registerApiVersion(StepRegistry registry) {
  registry
    ..define(
      'an installed account plugin with apiVersion {string} that has stored '
      'sign-in data',
      (ctx, args) async {
        final rig = await startManagementRig(ctx);
        await rig.install(_id, api: args[0]! as String);
        await rig.seed(_id);
        await rig.signIn(_id);
        ctx
          ..['keychainBefore'] = rig.keychain.items
          ..['accountBefore'] = await rig.accounts.account(_id);
        expect(rig.state.stateOf(_id), isA<PluginEnabled>());
      },
    )
    ..define('an app update drops support for API major {string}', (
      ctx,
      args,
    ) async {
      final rig = managementRig(ctx);
      final dropped = int.parse(args[0]! as String);
      // The updated app supports only the next major.
      await rig.restart(api: HostApiSupport(major: dropped + 1, minor: 0));
    })
    ..define('the plugin state is {string}', (ctx, args) {
      final state = managementRig(ctx).state.stateOf(_id);
      expect(state, isA<PluginNeedsUpdate>());
      expect(_needsUpdateLabel(), args[0]);
      expect((state! as PluginNeedsUpdate).kind, NeedsUpdateKind.pluginTooOld);
    })
    ..define('the plugin receives no calls', (ctx, args) async {
      final rig = managementRig(ctx);
      final before = rig.dispatcher.of(_id).length;
      final result = await rig.gateway.search(
        _id,
        const PluginSearchQuery(text: 'ok'),
      );
      final error = (result as GatewayFailure<PluginSearchPage>).error;
      expect(error.code, GatewayErrorCode.disabled);
      expect(error.reason, 'needs-update');
      expect(rig.scheduler.pluginIds, isNot(contains(_id)));
      expect(rig.dispatcher.of(_id), hasLength(before));
    })
    ..define("the plugin's account data is retained", (ctx, args) async {
      final rig = managementRig(ctx);
      expect(rig.keychain.items, ctx['keychainBefore']);
      expect(rig.keychain.items, isNotEmpty);
      expect(await rig.kvRows(_id), 1);
      // The cached account, read back from the database after the restart.
      final before = ctx['accountBefore']! as PluginAccountSnapshot;
      final after = await rig.accounts.account(_id);
      expect(after.state, before.state);
      expect(after.summary, before.summary);
      expect(after.updatedAt!.isAtSameMomentAs(before.updatedAt!), isTrue);
      expect(await rig.installed.byId(_id), isNotNull);
    })
    ..define('the user installs a plugin with apiVersion {string}', (
      ctx,
      args,
    ) async {
      final host = ctx['host'];
      if (host is! HostApiSupport) {
        throw StateError('No host API support set by a Given step');
      }
      final rig = await startManagementRig(ctx);
      await rig.restart(api: host);
      await _install(
        ctx,
        rig,
        PackageBytesSource(
          await rig.package(_id, api: args[0]! as String),
          name: '$_id.golpo',
        ),
      );
    });
}

void _registerInstallSources(StepRegistry registry) {
  registry
    ..define('a package file whose bundle hash does not match its manifest', (
      ctx,
      args,
    ) async {
      final rig = await startManagementRig(ctx);
      ctx['packageFile'] = await rig.damagedPackage(_id);
    })
    ..define('the user installs from that package file', (ctx, args) async {
      final bytes = _get<List<int>>(ctx, 'packageFile', 'No package file');
      await _install(
        ctx,
        managementRig(ctx),
        PackageBytesSource(bytes, name: 'plugin.golpo'),
      );
    })
    ..define('the package error is {string}', (ctx, args) {
      final outcome = ctx['installOutcome'];
      if (outcome is! PackageInvalid) {
        throw StateError('Expected a package error, got $outcome');
      }
      expect(outcome.error.codeName, args[0]);
    })
    ..define('the install offers no way to continue', (ctx, args) async {
      final outcome = ctx['installOutcome'];
      expect(outcome, isA<InstallRefused>());
      // The consent screen is never reached and nothing is installed.
      expect(ctx['consentRequests'], isEmpty);
      expect(await managementRig(ctx).installed.all(), isEmpty);
    })
    ..define('a valid package waiting at the consent step', (ctx, args) async {
      final rig = await startManagementRig(ctx);
      ctx['installedBefore'] = await rig.installed.all();
      ctx['stateBefore'] = await InstallState.capture(rig.root, rig.db);
      final asked = Completer<ConsentRequest>();
      final answer = Completer<ConsentDecision>();
      ctx['consentAnswer'] = answer;
      ctx['pendingInstall'] = rig.installer.install(
        PackageBytesSource(await rig.package(_id), name: '$_id.golpo'),
        consent: (request) {
          asked.complete(request);
          return answer.future;
        },
      );
      // Everything is staged and validated; the user has not answered.
      final request = await asked.future;
      expect(request.pluginId, _id);
      final pending = ctx['pendingInstall']! as Future<InstallOutcome>;
      addTearDown(() async {
        if (!answer.isCompleted) answer.complete(ConsentDecision.decline);
        await pending;
      });
    })
    ..define('the user cancels the install', (ctx, args) async {
      final answer = _get<Completer<ConsentDecision>>(
        ctx,
        'consentAnswer',
        'No consent pending',
      );
      answer.complete(ConsentDecision.decline);
      final outcome = await _get<Future<InstallOutcome>>(
        ctx,
        'pendingInstall',
        'No install pending',
      );
      expect(outcome, isA<InstallCancelled>());
      ctx['installOutcome'] = outcome;
    })
    ..define('no plugin files, storage or settings remain for that plugin id', (
      ctx,
      args,
    ) async {
      final rig = managementRig(ctx);
      await expectNoTraceOf(rig.root, rig.db, _id);
      expect(await rig.leftovers(_id), isEmpty);
      expect(await rig.kvRows(_id), 0);
      await expectNoResidue(
        rig.root,
        rig.db,
        _get<InstallState>(ctx, 'stateBefore', 'No state recorded'),
      );
    })
    ..define('the installed plugin list is unchanged', (ctx, args) async {
      final rig = managementRig(ctx);
      final before = _get<List<InstalledPlugin>>(
        ctx,
        'installedBefore',
        'No list recorded',
      );
      expect(
        (await rig.installed.all()).map((p) => p.pluginId),
        before.map((p) => p.pluginId),
      );
      expect(rig.state.stateOf(_id), isNull);
    });
}
