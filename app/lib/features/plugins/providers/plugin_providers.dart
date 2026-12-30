import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/network_settings_providers.dart';
import 'package:golpo/features/library/edit/book_editor_provider.dart';
import 'package:golpo/features/plugins/providers/plugin_host_port.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

export 'package:golpo/features/plugins/providers/plugin_host_port.dart'
    show PluginHostPort, pluginHostPortProvider;

// Read side of the plugin screens. Every provider reads the host through
// [pluginHostPortProvider] only, re-reads when the matching change stream
// fires, surfaces a failing read as an error state (never an exception into
// the widget tree) and cancels its subscription when it is disposed.

/// Emits `load()` once on listen and again after every event of [triggers].
///
/// The trigger subscription is made before the first load, so no event is
/// lost. Loads never overlap: an event during a load schedules one more
/// load afterwards. A failing load emits an error and the next event retries.
Stream<T> reloadingStream<T>(
  Stream<Object?> triggers,
  Future<T> Function() load,
) {
  late final StreamController<T> controller;
  StreamSubscription<Object?>? subscription;
  var loading = false;
  var again = false;

  Future<void> run() async {
    if (loading) {
      again = true;
      return;
    }
    loading = true;
    try {
      do {
        again = false;
        try {
          final value = await load();
          if (!controller.isClosed) controller.add(value);
        } on Object catch (e, s) {
          if (!controller.isClosed) controller.addError(e, s);
        }
      } while (again && !controller.isClosed);
    } finally {
      loading = false;
    }
  }

  controller = StreamController<T>(
    onListen: () {
      subscription = triggers.listen((_) => unawaited(run()));
      unawaited(run());
    },
    onCancel: () async {
      await subscription?.cancel();
      subscription = null;
      await controller.close();
    },
  );
  return controller.stream;
}

/// Whether the app offers its bundled plugins, to be installed one by one,
/// instead of installing them at its first start (open-store-plugins design
/// D3). It decides the words and buttons of the plugin screens only.
final bundledPluginsOfferedProvider = Provider<bool>(
  (ref) =>
      ref.watch(pluginHostPortProvider).bundledPlugins ==
      BundledPluginMode.offer,
);

/// Every installed plugin, sorted by display name then id, updated when any
/// plugin's record, state or suspension changes.
final installedPluginsProvider =
    StreamProvider.autoDispose<List<InstalledPluginView>>((ref) {
      final host = ref.watch(pluginHostPortProvider);
      return reloadingStream(host.pluginChanges, () async {
        final infos = {
          for (final i in await host.installedPlugins()) i.pluginId: i,
        };
        final views = [
          for (final s in await host.statuses())
            InstalledPluginView.from(s, infos[s.pluginId]),
        ]..sort(comparePlugins);
        return List.unmodifiable(views);
      });
    });

/// One plugin by id: data null when it is not installed.
final pluginStatusProvider = Provider.autoDispose
    .family<AsyncValue<InstalledPluginView?>, String>((ref, pluginId) {
      return ref
          .watch(installedPluginsProvider)
          .whenData(
            (all) => all.where((p) => p.pluginId == pluginId).firstOrNull,
          );
    });

/// The cached account of one plugin, with a [PluginAccountController.refresh]
/// action. Follows the account service's change stream.
final pluginAccountProvider = AsyncNotifierProvider.autoDispose
    .family<PluginAccountController, AccountView, String>(
      PluginAccountController.new,
    );

class PluginAccountController extends AsyncNotifier<AccountView> {
  PluginAccountController(this.pluginId);

  final String pluginId;

  @override
  Future<AccountView> build() async {
    final host = ref.watch(pluginHostPortProvider);
    final sub = host.accountChanges.where((c) => c.pluginId == pluginId).listen(
      (c) {
        final current = state.value;
        state = AsyncData(
          AccountView.fromSnapshot(c.snapshot)
              .copyWith(refreshing: current?.refreshing),
        );
      },
    );
    ref.onDispose(() => unawaited(sub.cancel()));
    return AccountView.fromSnapshot(await host.account(pluginId));
  }

  /// Re-reads the account from the plugin (the host throttles repeated
  /// calls). Keeps the last-known values on failure.
  Future<AccountRefreshOutcome> refresh() async {
    final host = ref.read(pluginHostPortProvider);
    final before = state.value;
    if (before != null) {
      state = AsyncData(before.copyWith(refreshing: true, clearFailure: true));
    }
    try {
      final result = await host.refreshAccount(pluginId);
      if (!ref.mounted) return const AccountRefreshed();
      switch (result) {
        case GatewaySuccess(:final value):
          state = AsyncData(AccountView.fromSnapshot(value));
          return const AccountRefreshed();
        case GatewayFailure(:final error):
          final failure = mapAccountFailure(error);
          final latest = state.value ?? before;
          if (latest != null) {
            state = AsyncData(
              latest.copyWith(refreshing: false, lastRefreshFailure: failure),
            );
          }
          return AccountRefreshFailed(failure);
      }
    } on Object {
      const failure = AccountRefreshFailure(AccountRefreshFailureKind.other);
      if (ref.mounted) {
        final latest = state.value ?? before;
        if (latest != null) {
          state = AsyncData(
            latest.copyWith(refreshing: false, lastRefreshFailure: failure),
          );
        }
      }
      return const AccountRefreshFailed(failure);
    }
  }
}

/// An installed plugin that has an account, with its account state.
final class PluginAccountEntry {
  const PluginAccountEntry(this.plugin, this.account);
  final InstalledPluginView plugin;
  final AsyncValue<AccountView> account;
}

/// The account summary of every installed plugin that has the `account`
/// capability, in list order.
final pluginAccountsProvider =
    Provider.autoDispose<AsyncValue<List<PluginAccountEntry>>>((ref) {
      return ref
          .watch(installedPluginsProvider)
          .whenData(
            (all) => [
              for (final p in all.where((p) => p.hasAccount))
                PluginAccountEntry(
                  p,
                  ref.watch(pluginAccountProvider(p.pluginId)),
                ),
            ],
          );
    });

/// Unacknowledged credit alerts of all plugins, newest first.
final creditAlertsProvider = StreamProvider.autoDispose<List<CreditAlertView>>((
  ref,
) {
  final host = ref.watch(pluginHostPortProvider);
  return reloadingStream(host.creditAlertChanges, () async {
    final names = {
      for (final i in await host.installedPlugins()) i.pluginId: i.name,
    };
    final alerts = await host.creditAlerts();
    final views =
        [
          for (final a in alerts)
            CreditAlertView.from(a, names[a.pluginId] ?? a.pluginId),
        ]..sort((a, b) {
          final byTime = b.raisedAt.compareTo(a.raisedAt);
          return byTime != 0 ? byTime : b.id.compareTo(a.id);
        });
    return List.unmodifiable(views);
  });
});

/// Unacknowledged credit alerts of one plugin, newest first.
final pluginCreditAlertsProvider = Provider.autoDispose
    .family<AsyncValue<List<CreditAlertView>>, String>((ref, pluginId) {
      return ref
          .watch(creditAlertsProvider)
          .whenData(
            (all) => [
              for (final a in all)
                if (a.pluginId == pluginId) a,
            ],
          );
    });

/// The built-in plugins the app ships, with their install state, sorted by
/// name then id. Listed in both editions.
final builtInPluginsProvider =
    StreamProvider.autoDispose<List<BuiltInPluginEntry>>((ref) {
      final host = ref.watch(pluginHostPortProvider);
      return reloadingStream(host.pluginChanges, () async {
        final packages = await host.bundledPackages();
        final seeded = await host.seededBundledIds();
        final installed = {
          for (final i in await host.installedPlugins()) i.pluginId: i,
        };
        final entries =
            <BuiltInPluginEntry>[
              for (final p in packages) _builtIn(p, installed[p.id], seeded),
            ]..sort((a, b) {
              final byName = a.name.toLowerCase().compareTo(
                b.name.toLowerCase(),
              );
              return byName != 0 ? byName : a.pluginId.compareTo(b.pluginId);
            });
        return List.unmodifiable(entries);
      });
    });

BuiltInPluginEntry _builtIn(
  BundledPluginPackage package,
  PluginInstallInfo? installed,
  Set<String> seeded,
) {
  final BundledPluginPackage(:id, version: bundledVersion) = package;
  if (installed == null) {
    return BuiltInPluginEntry(
      pluginId: id,
      name: package.name,
      description: package.description,
      bundledVersion: bundledVersion,
      status: seeded.contains(id)
          ? BuiltInStatus.removedByUser
          : BuiltInStatus.available,
      onlyOnRequest: package.onlyOnRequest,
    );
  }
  final bundled = SemanticVersion.tryParse(bundledVersion);
  final have = SemanticVersion.tryParse(installed.version);
  return BuiltInPluginEntry(
    pluginId: id,
    name: installed.name,
    description: package.description,
    bundledVersion: bundledVersion,
    installedVersion: installed.version,
    status: BuiltInStatus.installed,
    updateAvailable: bundled != null && have != null && bundled > have,
    onlyOnRequest: package.onlyOnRequest,
  );
}

/// The plugin ids with an action in progress (enable, disable, remove), so
/// a screen can disable the control.
class PluginActions extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  PluginHostPort get _host => ref.read(pluginHostPortProvider);

  Future<T> _busy<T>(String pluginId, Future<T> Function() body) async {
    state = {...state, pluginId};
    try {
      return await body();
    } finally {
      if (ref.mounted) state = {...state}..remove(pluginId);
    }
  }

  /// Switches the plugin on.
  Future<PluginToggleOutcome> enable(String pluginId) =>
      _busy(pluginId, () async {
        try {
          return switch (await _host.enable(pluginId)) {
            Enabled() => const PluginToggled(enabled: true),
            AlreadyEnabled() => const PluginToggleUnchanged(),
            EnableRefused(:final state) => PluginToggleRefused(
              mapPluginState(state),
            ),
            PluginUnknown() => const PluginToggleUnknown(),
          };
        } on Object {
          return const PluginToggleFailed();
        }
      });

  /// Switches the plugin off.
  Future<PluginToggleOutcome> disable(String pluginId) =>
      _busy(pluginId, () async {
        try {
          return switch (await _host.disable(pluginId)) {
            Disabled() => const PluginToggled(enabled: false),
            AlreadyDisabled() => const PluginToggleUnchanged(),
            PluginUnknown() => const PluginToggleUnknown(),
          };
        } on Object {
          return const PluginToggleFailed();
        }
      });

  /// Lets the plugin contact any website, or only the listed ones again.
  /// False when that could not be stored. The screen asks the user first
  /// (`confirmAnyWebsite`).
  Future<bool> setAnyWebsite(String pluginId, {required bool allowed}) =>
      _busy(pluginId, () async {
        final Object host = _host;
        if (host is! PluginAnyWebsitePort) return false;
        try {
          return await host.setAnyWebsite(pluginId, allowed: allowed);
        } on Object {
          return false;
        }
      });

  /// Counts the plugin's in-progress downloads (what the remove dialog says).
  /// Zero when the downloads cannot be read.
  Future<int> inProgressDownloads(String pluginId) async {
    try {
      return await ref
          .read(downloadsControllerProvider)
          .inProgressCount(pluginId);
    } on Object {
      return 0;
    }
  }

  /// How many books hold details the plugin added (what the remove question's
  /// switch says); zero when it added none or the library cannot be read.
  Future<int> detailBooks(String pluginId) async {
    try {
      final cleanup = await ref.read(pluginDetailsCleanupProvider.future);
      return await cleanup.books(pluginId);
    } on Object {
      return 0;
    }
  }

  /// With [removeDetails], the details the plugin added go too, after the
  /// plugin was removed and never when the removal failed; if that fails the
  /// plugin stays removed and the outcome says so (design D9).
  ///
  /// Cancels the plugin's in-progress downloads (audiobooks and texts), THEN
  /// removes the plugin and its data (finished books stay). The order keeps
  /// a download from calling a plugin that is already gone. A cancel that
  /// fails stops here: the plugin stays installed.
  Future<PluginRemoveOutcome> remove(
    String pluginId, {
    bool removeDetails = false,
  }) => _busy(pluginId, () async {
    var cancelled = 0;
    try {
      cancelled = await ref
          .read(downloadsControllerProvider)
          .cancelAllForPlugin(pluginId);
    } on Object {
      return const PluginRemoveFailed();
    }
    try {
      final result = await _host.remove(pluginId);
      if (result is Removed || result is RemovedWithLeftovers) {
        await _forgetNetworkOverride(pluginId);
      }
      final detailsFailed =
          removeDetails &&
          (result is Removed || result is RemovedWithLeftovers) &&
          !await _removeDetails(pluginId);
      return switch (result) {
        Removed(:final report) => PluginRemoved(
          remoteSession: mapRemoteSignOut(report.signOut),
          cancelledDownloads: cancelled,
          detailsNotRemoved: detailsFailed,
        ),
        RemovedWithLeftovers(:final report) => PluginRemovedWithLeftovers(
          report.failedSteps,
          remoteSession: mapRemoteSignOut(report.signOut),
          cancelledDownloads: cancelled,
          detailsNotRemoved: detailsFailed,
        ),
        RemoveNotInstalled() => PluginRemoveNotInstalled(
          cancelledDownloads: cancelled,
        ),
        RemoveFailed() => PluginRemoveFailed(cancelledDownloads: cancelled),
        RemoveSuperseded() => PluginRemoveSuperseded(
          cancelledDownloads: cancelled,
        ),
      };
    } on Object {
      return PluginRemoveFailed(cancelledDownloads: cancelled);
    }
  });

  /// Removes the details and unused covers of the removed plugin; false when
  /// that failed.
  Future<bool> _removeDetails(String pluginId) async {
    try {
      final cleanup = await ref.read(pluginDetailsCleanupProvider.future);
      await cleanup.remove(pluginId);
      return true;
    } on Object {
      return false;
    }
  }

  /// Drops the removed plugin's download network override, so a plugin
  /// installed again later starts from the global setting. A failure here
  /// never turns a finished removal into a failed one.
  Future<void> _forgetNetworkOverride(String pluginId) async {
    try {
      final settings = await ref.read(downloadNetworkSettingsProvider.future);
      await settings.forgetPlugin(pluginId);
    } on Object {
      // The override stays; it is harmless without the plugin.
    }
  }

  /// Marks a credit alert as seen.
  Future<AcknowledgeOutcome> acknowledgeAlert(int alertId) async {
    try {
      return await _host.acknowledgeCreditAlert(alertId)
          ? AcknowledgeOutcome.acknowledged
          : AcknowledgeOutcome.notFound;
    } on Object {
      return AcknowledgeOutcome.failed;
    }
  }

  /// Installs the offered plugin [pluginId] after [consent] accepted it.
  Future<OfferedInstallOutcome> installOffered(
    String pluginId, {
    required ConsentHook consent,
  }) => _busy(pluginId, () async {
    final Object host = _host;
    if (host is! OfferedPluginPort) return OfferedInstallOutcome.failed;
    try {
      final result = await host.installOffered(pluginId, consent);
      return switch (result.status) {
        BundledSeedStatus.installed ||
        BundledSeedStatus.current => OfferedInstallOutcome.installed,
        BundledSeedStatus.cancelled => OfferedInstallOutcome.cancelled,
        _ => OfferedInstallOutcome.failed,
      };
    } on Object {
      return OfferedInstallOutcome.failed;
    }
  });

  /// "Restore built-in plugins".
  Future<RestoreBuiltInsOutcome> restoreBuiltIns() async {
    try {
      final report = await _host.restoreBuiltIns();
      return BuiltInsRestored(
        restored: [
          for (final r in report.results)
            if (r.status == BundledSeedStatus.installed) r.pluginId,
        ],
        problems: [for (final r in report.problems) r.pluginId],
      );
    } on Object {
      return const BuiltInsRestoreFailed();
    }
  }
}

/// Actions on plugins; its state is the ids with an action running.
final pluginActionsProvider = NotifierProvider<PluginActions, Set<String>>(
  PluginActions.new,
);
