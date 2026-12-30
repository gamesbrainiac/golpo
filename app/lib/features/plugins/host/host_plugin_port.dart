/// The Plugins screens' ports over the app's plugin host (task 8.6 of
/// add-plugin-runtime; design W9).
///
/// [HostPluginPort] implements [PluginHostPort], [PluginSettingsPort] and
/// [PluginLogPort] over a started `PluginHost`. The screens never wait
/// for the host themselves: [DeferredPluginHostPort] and
/// [DeferredPluginSettingsPort] wrap the handle future of
/// `pluginHostProvider`, so
///
/// * while the host starts, every read simply has not answered yet (the
///   providers stay loading and the screens show their loading state);
/// * when the host could not start, every read fails with
///   [PluginHostUnavailableError] carrying the reason, which the screens
///   show as "Plugins could not start" (no retry loop: the start is not
///   repeated);
/// * change streams of an unavailable host are empty.
library;

import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show ProviderException;
import 'package:golpo/features/plugins/providers/plugin_host_port.dart';
import 'package:golpo/features/plugins/providers/plugin_log_port.dart';
import 'package:golpo/features/plugins/providers/plugin_settings_port.dart';
import 'package:golpo/features/plugins/update/link_update_port.dart';
import 'package:golpo/features/plugins/update/link_update_text.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:path/path.dart' as p;

/// The plugin host could not start; [reason] is the plain-words reason the
/// Plugins screen shows.
final class PluginHostUnavailableError implements Exception {
  const PluginHostUnavailableError(this.reason);

  final String reason;

  @override
  String toString() => 'PluginHostUnavailableError($reason)';
}

/// The reason in [error] when it says the plugin host could not start
/// (directly or wrapped by Riverpod), else null.
String? pluginHostUnavailableReason(Object error) {
  if (error is PluginHostUnavailableError) return error.reason;
  if (error is ProviderException) {
    final inner = error.exception;
    if (inner is PluginHostUnavailableError) return inner.reason;
  }
  return null;
}

/// The ports over a started [host].
final class HostPluginPort
    implements
        PluginHostPort,
        OfferedPluginPort,
        PluginAnyWebsitePort,
        PluginSettingsPort,
        PluginLogPort,
        PluginUpdatePort {
  /// [checker] is the link update checker (task 6.14); null in tests that do
  /// not exercise updates.
  HostPluginPort(this.host, {this.checker});

  final PluginHost host;
  final LinkUpdateChecker? checker;

  @override
  BundledPluginMode get bundledPlugins => host.bundledPlugins;

  final _alerts = StreamController<void>.broadcast();

  // -------------------------------------------------------------------------
  // Logs. The host store redacts every read; nothing is redacted again here.

  @override
  Stream<List<StoredPluginLog>> watchLog(String pluginId) => host.logs.watch(
    pluginId,
    limit: maxLogEntriesPerPlugin + maxRequestLogEntriesPerPlugin,
  );

  @override
  Future<List<StoredPluginLog>> exportLog(String pluginId) =>
      host.logs.export(pluginId);

  @override
  Future<StoredPluginLog?> readLogEntry(String pluginId, int entryId) async {
    final found = await host.logs.query(
      pluginId,
      beforeId: entryId + 1,
      limit: 1,
    );
    return found.where((e) => e.id == entryId).firstOrNull;
  }

  @override
  Future<void> clearLog(String pluginId) => host.logs.clear(pluginId);

  @override
  Stream<DateTime?> watchDetailedLog(String pluginId) =>
      host.logs.detail.watch(pluginId);

  @override
  Future<void> setDetailedLog(String pluginId, {required bool on}) => on
      ? host.logs.detail.turnOn(pluginId)
      : host.logs.detail.turnOff(pluginId);

  // -------------------------------------------------------------------------
  // Plugins.

  @override
  Stream<void> get pluginChanges =>
      _merge([host.state.changes, host.scheduler.suspensionChanges]);

  @override
  Future<List<PluginInstallInfo>> installedPlugins() async {
    final layout = host.state.layout;
    return [
      for (final plugin in await host.installed.all())
        PluginInstallInfo(
          pluginId: plugin.pluginId,
          name: plugin.manifest.name,
          version: plugin.version,
          trust: switch (plugin.trust) {
            TrustLevel.firstParty => PluginTrust.firstParty,
            TrustLevel.unverified => PluginTrust.unverified,
          },
          publisher: plugin.manifest.author.name,
          signerKeyId: plugin.signerKeyId,
          capabilities: plugin.manifest.capabilities.toSet(),
          iconPath: plugin.manifest.icon == null
              ? null
              : p.join(
                  plugin.directory(layout).path,
                  plugin.manifest.icon!.file,
                ),
          networkDomains: plugin.manifest.permissions.network,
          anyWebsiteAllowed: plugin.anyWebsiteAllowed,
          signInDomains: plugin.manifest.permissions.signInDomains,
          usesSecureStorage: plugin.manifest.permissions.secureStorage,
          settings: plugin.manifest.settings,
        ),
    ];
  }

  @override
  Future<List<PluginStatus>> statuses() async => host.state.all();

  @override
  Future<EnableOutcome> enable(String pluginId) => host.state.enable(pluginId);

  @override
  Future<DisableOutcome> disable(String pluginId) =>
      host.state.disable(pluginId);

  @override
  Future<RemoveOutcome> remove(String pluginId) => host.remove(pluginId);

  @override
  Future<bool> setAnyWebsite(String pluginId, {required bool allowed}) =>
      host.state.setAnyWebsite(pluginId, allowed: allowed);

  // -------------------------------------------------------------------------
  // Accounts and credit alerts.

  @override
  Stream<PluginAccountChange> get accountChanges => host.accounts.changes;

  @override
  Future<PluginAccountSnapshot> account(String pluginId) =>
      host.accounts.account(pluginId);

  @override
  Future<GatewayResult<PluginAccountSnapshot>> refreshAccount(
    String pluginId,
  ) => host.accounts.refresh(pluginId);

  /// Fires after an alert is raised (the ledger's stream, which also reports
  /// an acknowledgement but only after it is stored) and after one is
  /// acknowledged here.
  @override
  Stream<void> get creditAlertChanges =>
      _merge([host.creditLedger.changes, _alerts.stream]);

  @override
  Future<List<CreditAlert>> creditAlerts({
    String? pluginId,
    bool includeAcknowledged = false,
  }) => host.creditLedger.alerts(
    pluginId: pluginId,
    includeAcknowledged: includeAcknowledged,
  );

  @override
  Future<bool> acknowledgeCreditAlert(int id) async {
    final done = await host.creditLedger.acknowledge(id);
    if (done && !_alerts.isClosed) _alerts.add(null);
    return done;
  }

  // -------------------------------------------------------------------------
  // Updates of plugins installed from a link (task 6.14). What the last check
  // found is kept in memory for this run: only "update available" is
  // remembered, and the host's own record keeps the daily limit.

  final _found = <String, UpdateAvailable>{};
  final _updateEvents = StreamController<void>.broadcast();

  void _noteResult(UpdateCheckResult result) {
    switch (result) {
      case final UpdateAvailable found:
        _found[result.pluginId] = found;
        _updateEvents.add(null);
      case UpToDate():
        if (_found.remove(result.pluginId) != null) _updateEvents.add(null);
      case CheckFailed() || CheckSkipped():
        break;
    }
  }

  @override
  Stream<void> get updateChanges =>
      _merge([host.state.changes, _updateEvents.stream]);

  @override
  Future<Map<String, PluginUpdateInfo>> updateInfo() async {
    final bundled = await host.bundledUpdates();
    final all = await host.installed.all();
    final links = checker != null;
    return {
      for (final plugin in all)
        if (bundled[plugin.pluginId] case final version?)
          plugin.pluginId: PluginUpdateInfo(
            pluginId: plugin.pluginId,
            kind: PluginUpdateKind.bundled,
            availableVersion: version,
          )
        else if (links &&
            (plugin.updateSource != null ||
                plugin.sourceKind == InstallSourceKind.file))
          plugin.pluginId: PluginUpdateInfo(
            pluginId: plugin.pluginId,
            kind: plugin.updateSource != null
                ? PluginUpdateKind.link
                : PluginUpdateKind.byHand,
            checksOn: plugin.updateChecks,
            availableVersion: switch (_found[plugin.pluginId]) {
              final f? when f.installedVersion == plugin.version =>
                f.availableVersion,
              _ => null,
            },
            fullConsent: _found[plugin.pluginId]?.fullConsent ?? false,
          ),
    };
  }

  @override
  Future<PluginUpdateCheckResult> checkForUpdates(String pluginId) async {
    final checker = this.checker;
    if (checker == null) {
      return const PluginUpdateCheckResult(updateCouldNotCheckMessage);
    }
    final result = await checker.check(
      pluginId,
      trigger: UpdateCheckTrigger.byHand,
    );
    _noteResult(result);
    return switch (result) {
      UpdateAvailable(:final availableVersion) => PluginUpdateCheckResult(
        updateAvailableVersionLine(availableVersion),
        updateAvailable: true,
      ),
      UpToDate() => const PluginUpdateCheckResult(updateUpToDateMessage),
      CheckFailed(:final userMessage) => PluginUpdateCheckResult(userMessage),
      CheckSkipped(reason: UpdateCheckSkip.checksTurnedOff) =>
        const PluginUpdateCheckResult(updateChecksTurnedOffMessage),
      CheckSkipped() => const PluginUpdateCheckResult(
        updateCouldNotCheckMessage,
      ),
    };
  }

  @override
  Future<void> checkScheduled() async {
    final checker = this.checker;
    if (checker == null) return;
    for (final result in await checker.checkAll()) {
      _noteResult(result);
    }
  }

  @override
  Future<bool> setUpdateChecks(String pluginId, {required bool enabled}) async {
    final done = await host.installed.setUpdateChecks(
      pluginId,
      enabled: enabled,
    );
    if (done) _updateEvents.add(null);
    return done;
  }

  @override
  Future<PluginUpdateApplyResult> applyUpdate(
    String pluginId,
    ConsentHook consent,
  ) async {
    try {
      final bundled = await host.updateBundled(pluginId, consent: consent);
      final checker = this.checker;
      if (bundled == null && checker == null) {
        return const PluginUpdateApplyResult(updateCouldNotCheckMessage);
      }
      final outcome =
          bundled ?? await checker!.applyUpdate(pluginId, consent: consent);
      switch (outcome) {
        case Updated(:final plugin):
          _found.remove(pluginId);
          _updateEvents.add(null);
          return PluginUpdateApplyResult(
            'Updated ${plugin.manifest.name} to ${plugin.version}',
            updated: true,
          );
        case final InstallRefused refused:
          return PluginUpdateApplyResult(refused.userMessage);
        case InstallCancelled():
          return const PluginUpdateApplyResult(
            'The update was cancelled and nothing was changed',
          );
        default:
          return const PluginUpdateApplyResult(
            'The plugin could not be updated. Nothing was changed.',
          );
      }
    } on Object {
      return const PluginUpdateApplyResult(
        'The plugin could not be updated. Nothing was changed.',
      );
    }
  }

  // -------------------------------------------------------------------------
  // Built-in plugins.

  @override
  Future<List<BundledPluginPackage>> bundledPackages() =>
      host.catalog.packages();

  @override
  Future<Set<String>> seededBundledIds() => host.seeds.all();

  @override
  Future<BundledSeedReport> restoreBuiltIns() => host.restoreBuiltIns();

  @override
  Future<BundledSeedResult> installOffered(
    String pluginId,
    ConsentHook consent,
  ) => host.installOffered(pluginId, consent: consent);

  // -------------------------------------------------------------------------
  // Settings.

  @override
  Stream<void> settingsChanges(String pluginId) =>
      host.settings.changes(pluginId);

  @override
  Future<Map<String, Object?>> readSettings(String pluginId) =>
      host.settings.valuesFor(pluginId);

  @override
  Future<SettingWriteStatus> writeSetting(
    String pluginId,
    String key,
    Object value,
  ) async {
    if (host.state.manifestOf(pluginId) == null) {
      return SettingWriteStatus.notInstalled;
    }
    try {
      await host.settings.set(pluginId, key, value);
      return SettingWriteStatus.saved;
    } on PluginSettingRejected {
      return SettingWriteStatus.rejected;
    }
  }

  @override
  Future<SettingWriteStatus> resetSetting(String pluginId, String key) async {
    if (host.state.manifestOf(pluginId) == null) {
      return SettingWriteStatus.notInstalled;
    }
    try {
      await host.settings.reset(pluginId, key);
      return SettingWriteStatus.saved;
    } on PluginSettingRejected {
      return SettingWriteStatus.rejected;
    }
  }

  @override
  Future<bool> isSecretSet(String pluginId, String key) =>
      host.secretSettings.isSet(pluginId, key);

  @override
  Future<SecretWriteStatus> writeSecret(
    String pluginId,
    String key,
    String value,
  ) async {
    if (host.state.manifestOf(pluginId) == null) {
      return SecretWriteStatus.notInstalled;
    }
    return secretStatusOf(
      () => host.secretSettings.write(pluginId, key, value),
    );
  }

  @override
  Future<SecretWriteStatus> removeSecret(String pluginId, String key) async {
    if (host.state.manifestOf(pluginId) == null) {
      return SecretWriteStatus.notInstalled;
    }
    return secretStatusOf(() => host.secretSettings.delete(pluginId, key));
  }
}

/// Runs a secret store operation and maps what it throws to a status. The
/// exceptions carry no value; nothing of them is kept either.
Future<SecretWriteStatus> secretStatusOf(Future<void> Function() run) async {
  try {
    await run();
    return SecretWriteStatus.saved;
  } on SecretSettingRejected catch (e) {
    return switch (e.problem) {
      SecretSettingProblem.blank => SecretWriteStatus.blank,
      SecretSettingProblem.tooLong => SecretWriteStatus.tooLong,
      SecretSettingProblem.invalidText => SecretWriteStatus.invalidText,
      SecretSettingProblem.notDeclared ||
      SecretSettingProblem.malformedName => SecretWriteStatus.notDeclared,
    };
  } on SecureStoreException {
    return SecretWriteStatus.keychainUnavailable;
  }
}

/// A broadcast stream of one event per event of any of [sources], each
/// source listened to only while the merged stream has a listener.
Stream<void> _merge(List<Stream<Object?>> sources) {
  return Stream<void>.multi((controller) {
    final subscriptions = [
      for (final source in sources) source.listen((_) => controller.add(null)),
    ];
    controller.onCancel = () async {
      for (final s in subscriptions) {
        await s.cancel();
      }
    };
  }, isBroadcast: true);
}

/// Waits for the host handle and delegates to a [HostPluginPort], or fails
/// every read with [PluginHostUnavailableError].
Future<HostPluginPort> _ready(
  Future<PluginHostHandle> handle, {
  Future<LinkUpdateChecker?> Function(PluginHost host)? checkerFor,
}) async {
  return switch (await handle) {
    PluginHostReady(:final host) => HostPluginPort(
      host,
      checker: await checkerFor?.call(host),
    ),
    PluginHostUnavailable(:final reason) => throw PluginHostUnavailableError(
      reason,
    ),
  };
}

Stream<T> _afterReady<T>(
  Future<HostPluginPort> port,
  Stream<T> Function(HostPluginPort port) stream,
) async* {
  final HostPluginPort ready;
  try {
    ready = await port;
  } on PluginHostUnavailableError {
    return;
  }
  yield* stream(ready);
}

/// [PluginHostPort] over the host handle of `pluginHostProvider`.
final class DeferredPluginHostPort
    implements
        PluginHostPort,
        OfferedPluginPort,
        PluginAnyWebsitePort,
        PluginUpdatePort {
  /// [checkerFor] builds the link update checker of the started host (task
  /// 6.14); without it no update is ever checked.
  DeferredPluginHostPort(
    Future<PluginHostHandle> handle, {
    required this.bundledPlugins,
    Future<LinkUpdateChecker?> Function(PluginHost host)? checkerFor,
  }) : _port = _ready(handle, checkerFor: checkerFor) {
    // A failed start is reported to each reader; the future itself must not
    // end as an unhandled error when nobody reads it.
    unawaited(_port.then<void>((_) {}, onError: (Object _) {}));
  }

  final Future<HostPluginPort> _port;

  @override
  final BundledPluginMode bundledPlugins;

  Future<T> _use<T>(Future<T> Function(HostPluginPort port) body) async =>
      body(await _port);

  @override
  Stream<void> get pluginChanges =>
      _afterReady(_port, (port) => port.pluginChanges);

  @override
  Future<List<PluginInstallInfo>> installedPlugins() =>
      _use((p) => p.installedPlugins());

  @override
  Future<List<PluginStatus>> statuses() => _use((p) => p.statuses());

  @override
  Stream<PluginAccountChange> get accountChanges =>
      _afterReady(_port, (port) => port.accountChanges);

  @override
  Future<PluginAccountSnapshot> account(String pluginId) =>
      _use((p) => p.account(pluginId));

  @override
  Future<GatewayResult<PluginAccountSnapshot>> refreshAccount(
    String pluginId,
  ) => _use((p) => p.refreshAccount(pluginId));

  @override
  Stream<void> get creditAlertChanges =>
      _afterReady(_port, (port) => port.creditAlertChanges);

  @override
  Future<List<CreditAlert>> creditAlerts({
    String? pluginId,
    bool includeAcknowledged = false,
  }) => _use(
    (p) => p.creditAlerts(
      pluginId: pluginId,
      includeAcknowledged: includeAcknowledged,
    ),
  );

  @override
  Future<bool> acknowledgeCreditAlert(int id) =>
      _use((p) => p.acknowledgeCreditAlert(id));

  @override
  Future<List<BundledPluginPackage>> bundledPackages() =>
      _use((p) => p.bundledPackages());

  @override
  Future<Set<String>> seededBundledIds() => _use((p) => p.seededBundledIds());

  @override
  Future<BundledSeedReport> restoreBuiltIns() =>
      _use((p) => p.restoreBuiltIns());

  @override
  Future<BundledSeedResult> installOffered(
    String pluginId,
    ConsentHook consent,
  ) => _use((p) => p.installOffered(pluginId, consent));

  @override
  Stream<void> get updateChanges =>
      _afterReady(_port, (port) => port.updateChanges);

  @override
  Future<Map<String, PluginUpdateInfo>> updateInfo() =>
      _use((p) => p.updateInfo());

  @override
  Future<PluginUpdateCheckResult> checkForUpdates(String pluginId) =>
      _use((p) => p.checkForUpdates(pluginId));

  @override
  Future<void> checkScheduled() => _use((p) => p.checkScheduled());

  @override
  Future<bool> setUpdateChecks(String pluginId, {required bool enabled}) =>
      _use((p) => p.setUpdateChecks(pluginId, enabled: enabled));

  @override
  Future<PluginUpdateApplyResult> applyUpdate(
    String pluginId,
    ConsentHook consent,
  ) => _use((p) => p.applyUpdate(pluginId, consent));

  @override
  Future<EnableOutcome> enable(String pluginId) =>
      _use((p) => p.enable(pluginId));

  @override
  Future<DisableOutcome> disable(String pluginId) =>
      _use((p) => p.disable(pluginId));

  @override
  Future<RemoveOutcome> remove(String pluginId) =>
      _use((p) => p.remove(pluginId));

  @override
  Future<bool> setAnyWebsite(String pluginId, {required bool allowed}) =>
      _use((p) => p.setAnyWebsite(pluginId, allowed: allowed));
}

/// [PluginSettingsPort] over the host handle of `pluginHostProvider`.
final class DeferredPluginSettingsPort implements PluginSettingsPort {
  DeferredPluginSettingsPort(Future<PluginHostHandle> handle)
    : _port = _ready(handle) {
    unawaited(_port.then<void>((_) {}, onError: (Object _) {}));
  }

  final Future<HostPluginPort> _port;

  @override
  Stream<void> settingsChanges(String pluginId) =>
      _afterReady(_port, (port) => port.settingsChanges(pluginId));

  @override
  Future<Map<String, Object?>> readSettings(String pluginId) async =>
      (await _port).readSettings(pluginId);

  @override
  Future<SettingWriteStatus> writeSetting(
    String pluginId,
    String key,
    Object value,
  ) async => (await _port).writeSetting(pluginId, key, value);

  @override
  Future<SettingWriteStatus> resetSetting(String pluginId, String key) async =>
      (await _port).resetSetting(pluginId, key);

  @override
  Future<bool> isSecretSet(String pluginId, String key) async =>
      (await _port).isSecretSet(pluginId, key);

  @override
  Future<SecretWriteStatus> writeSecret(
    String pluginId,
    String key,
    String value,
  ) async => (await _port).writeSecret(pluginId, key, value);

  @override
  Future<SecretWriteStatus> removeSecret(String pluginId, String key) async =>
      (await _port).removeSecret(pluginId, key);
}

/// [PluginLogPort] over the host handle of `pluginHostProvider`.
final class DeferredPluginLogPort implements PluginLogPort {
  DeferredPluginLogPort(Future<PluginHostHandle> handle)
    : _port = _ready(handle) {
    unawaited(_port.then<void>((_) {}, onError: (Object _) {}));
  }

  final Future<HostPluginPort> _port;

  @override
  Stream<List<StoredPluginLog>> watchLog(String pluginId) =>
      _afterReady(_port, (port) => port.watchLog(pluginId));

  @override
  Future<List<StoredPluginLog>> exportLog(String pluginId) async =>
      (await _port).exportLog(pluginId);

  @override
  Future<StoredPluginLog?> readLogEntry(String pluginId, int entryId) async =>
      (await _port).readLogEntry(pluginId, entryId);

  @override
  Future<void> clearLog(String pluginId) async =>
      (await _port).clearLog(pluginId);

  @override
  Stream<DateTime?> watchDetailedLog(String pluginId) =>
      _afterReady(_port, (port) => port.watchDetailedLog(pluginId));

  @override
  Future<void> setDetailedLog(String pluginId, {required bool on}) async =>
      (await _port).setDetailedLog(pluginId, on: on);
}
