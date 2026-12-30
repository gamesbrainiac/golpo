/// Plugin states, enable/disable with in-flight cancellation, and the
/// "Needs update" state (task 5.8 of add-plugin-runtime; plugin-management
/// spec, "Enable and disable" and "API version negotiation").
///
/// **States.** [PluginState] is the effective state of an installed plugin,
/// derived from the `plugin_installs` row and checks, never stored:
///
/// | state | who decides | the plugin may run |
/// | --- | --- | --- |
/// | [PluginInstallDamaged] | the row does not validate, or the installed files differ from the row ([InstalledPluginStore.checkFiles]) | no |
/// | [PluginLocked] | the signer, bundle or id/version is revoked (task 5.7) | no |
/// | [PluginRevocationUnverified] | no verified revocation list exists (task 5.7) | no |
/// | [PluginNeedsUpdate] | the host API cannot run the manifest's `apiVersion` ([checkApiCompatibility]) | no |
/// | [PluginDisabledByUser] | the row's `enabled` column is 0 | no |
/// | [PluginEnabled] | none of the above | yes |
///
/// **Precedence** is the table's order, first match wins: what is wrong
/// with the plugin is shown over the user's switch, and the user's switch
/// (the `enabled` column) is never overwritten to express anything else.
/// When the cause clears (a compatible version is installed, the host
/// supports the version again, the files are reinstalled) the state
/// returns to what the switch says. Suspension (faults, credit drop) is a
/// runtime condition on an enabled plugin and is read from the scheduler
/// ([PluginStatus.suspension]).
///
/// **Revocation** (task 5.7, `RevocationPolicy`): a locked plugin carries
/// the list's reason and is refused by [PluginStateService.enable] like the
/// other blocked states; the lock outlives the list and restarts (see
/// `plugin_locks.dart`). The state service built without a policy checks no
/// revocation, so the app must pass one.
///
/// **Disable ordering** ([PluginStateService.disable]). The gateway
/// consults [PluginStateService.plugin] before every call, so:
/// 1. Synchronously, before the first `await`, the id enters a "disabling"
///    set: from that instant the gateway refuses new calls (`disabled`).
///    Nothing can slip in afterwards because the set is only emptied after
///    step 3, and a failed write restores the previous view.
/// 2. The choice is written to the row. Only a persisted choice is
///    reported; if the write fails nothing else changed.
/// 3. With no `await` between the write's completion and the call, the
///    plugin is unregistered from the scheduler ([PluginScheduler.remove]):
///    its queue is failed, its running call is stopped, its runtime is
///    disposed (pending host operations, including a fetch, are aborted by
///    the runtime's cancellation) and the future completes when the worker
///    has exited. A call that reached the scheduler by another route finds
///    no plugin ([PluginNotInstalled]). `disable` returns after this, so no
///    plugin code runs after it returns.
///
/// Callers in flight through the gateway receive the `disabled` error
/// (reason null); callers on the scheduler directly receive
/// [PluginNotInstalled]. Disabling drops a stored suspension with the slot
/// (re-enabling is also how the user resumes a suspended plugin); it deletes
/// no data: storage, secure storage, cookies, settings, the account cache
/// and the key pin are other services' rows and are not touched.
///
/// **Following the row.** The scheduler's bundle (path, hash, host members)
/// and every host service that reads a manifest here (the fetch allowlist,
/// settings, sign-in) come from the installed row, so they are replaced
/// whenever the row's manifest changed, whatever the bundle's hash says: an
/// update may change permissions only. An unchanged manifest replaces nothing.
/// During the replacement a running call finishes on the old version with the
/// old manifest ([PluginStateService.manifestOf]), while the gateway already
/// checks new calls against the new one ([PluginStateService.plugin]); the
/// change is published at the moment between the two versions
/// ([PluginScheduler.replace], `onSwitched`), before any new code runs.
///
/// **Needs update** is derived on every [PluginStateService.reconcile]
/// (startup) and [PluginStateService.refresh] (after an install or update)
/// by [checkApiCompatibility] against the host's [HostApiSupport]: a newer
/// plugin API means the app is too old ([NeedsUpdateKind.appTooOld]), a
/// retired major means the plugin is ([NeedsUpdateKind.pluginTooOld]).
/// Nothing is persisted: a new app, or an installed compatible version,
/// changes the answer at the next evaluation. The account data of such a
/// plugin is kept (nothing is deleted).
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';

import '../gateway/gateway_plugins.dart';
import '../runtime/plugin_scheduler.dart';
import '../trust/plugin_locks.dart';
import 'install_layout.dart';
import 'installed_plugins.dart';

/// Why a plugin needs an update.
enum NeedsUpdateKind {
  /// The plugin declares a newer API than the app supports: update Golpo.
  appTooOld,

  /// The plugin declares an API major the app no longer supports: update
  /// the plugin.
  pluginTooOld,
}

/// The effective state of an installed plugin. See the library documentation
/// for the precedence.
sealed class PluginState {
  const PluginState();

  /// Whether the plugin may be called.
  bool get canRun => this is PluginEnabled;
}

/// The plugin may run.
final class PluginEnabled extends PluginState {
  const PluginEnabled();

  @override
  bool operator ==(Object other) => other is PluginEnabled;

  @override
  int get hashCode => 1;

  @override
  String toString() => 'PluginEnabled';
}

/// The user switched the plugin off.
final class PluginDisabledByUser extends PluginState {
  const PluginDisabledByUser();

  @override
  bool operator ==(Object other) => other is PluginDisabledByUser;

  @override
  int get hashCode => 2;

  @override
  String toString() => 'PluginDisabledByUser';
}

/// The running app cannot run the plugin ("Needs update"). The user's
/// switch is kept in the row.
final class PluginNeedsUpdate extends PluginState {
  const PluginNeedsUpdate(this.kind, this.error);

  final NeedsUpdateKind kind;

  /// `package.api-too-new` or `package.api-unsupported`, with a message safe
  /// to show.
  final PackageError error;

  @override
  bool operator ==(Object other) =>
      other is PluginNeedsUpdate && other.kind == kind && other.error == error;

  @override
  int get hashCode => Object.hash(kind, error);

  @override
  String toString() => 'PluginNeedsUpdate(${kind.name})';
}

/// The record or the installed files are not what was installed; reinstall.
final class PluginInstallDamaged extends PluginState {
  const PluginInstallDamaged(this.reason);

  /// Fixed text: `record-invalid`, `missing`, `unexpected-entry` or
  /// `hash-mismatch`.
  final String reason;

  @override
  bool operator ==(Object other) =>
      other is PluginInstallDamaged && other.reason == reason;

  @override
  int get hashCode => reason.hashCode;

  @override
  String toString() => 'PluginInstallDamaged($reason)';
}

/// Golpo revoked this plugin (its signer, bundle or id/version are on the
/// signed list): locked until it is updated to something not revoked, or
/// removed. The user's switch is kept in the row but `enable` is refused.
final class PluginLocked extends PluginState {
  const PluginLocked(this.lock);

  final PluginLock lock;

  /// The list's reason text (display-safe).
  String get reason => lock.reason;

  /// "Disabled by Golpo: " followed by the list's reason.
  String get message => lock.message;

  @override
  bool operator ==(Object other) => other is PluginLocked && other.lock == lock;

  @override
  int get hashCode => lock.hashCode;

  @override
  String toString() => 'PluginLocked(${lock.scope.name})';
}

/// No verified revocation list exists (the shipped list failed verification
/// and none was ever stored), so no plugin can be allowed. Not persisted:
/// it clears at the next evaluation that has a verified list. Nothing was
/// revoked, so the UI must not say so.
final class PluginRevocationUnverified extends PluginState {
  const PluginRevocationUnverified();

  @override
  bool operator ==(Object other) => other is PluginRevocationUnverified;

  @override
  int get hashCode => 3;

  @override
  String toString() => 'PluginRevocationUnverified';
}

/// What the management list needs about one plugin.
final class PluginStatus {
  const PluginStatus({
    required this.pluginId,
    required this.state,
    required this.userEnabled,
    this.version,
    this.name,
    this.suspension,
  });

  final String pluginId;
  final PluginState state;

  /// The user's own switch (the row's `enabled`), whatever [state] says.
  final bool userEnabled;

  /// The installed version, null when the record is invalid.
  final String? version;

  /// The manifest name, null when the record is invalid.
  final String? name;

  /// The runtime condition of an enabled plugin, when it is suspended.
  final PluginSuspension? suspension;

  @override
  String toString() => 'PluginStatus($pluginId, $state)';
}

/// A change published on [PluginStateService.changes].
final class PluginStateChange {
  const PluginStateChange(this.pluginId, this.status);

  final String pluginId;

  /// The new status; null when the plugin is no longer installed.
  final PluginStatus? status;
}

/// Result of [PluginStateService.disable].
sealed class DisableOutcome {
  const DisableOutcome();
}

/// The plugin is now disabled: nothing of it runs.
final class Disabled extends DisableOutcome {
  const Disabled();
}

/// It already was; nothing changed.
final class AlreadyDisabled extends DisableOutcome {
  const AlreadyDisabled();
}

/// Result of [PluginStateService.enable].
sealed class EnableOutcome {
  const EnableOutcome();
}

/// The plugin is enabled and registered with the scheduler.
final class Enabled extends EnableOutcome {
  const Enabled();
}

/// It already was; nothing changed.
final class AlreadyEnabled extends EnableOutcome {
  const AlreadyEnabled();
}

/// The plugin is blocked by [state] (needs update, damaged, locked): the
/// user's switch was not changed.
final class EnableRefused extends EnableOutcome {
  const EnableRefused(this.state);

  final PluginState state;
}

/// No such plugin is known to the service (run [PluginStateService.reconcile]
/// or [PluginStateService.refresh] after installing).
final class PluginUnknown implements DisableOutcome, EnableOutcome {
  const PluginUnknown();
}

class _Entry {
  _Entry({required this.row, required this.userEnabled, this.blocking});

  /// The record; null when it does not validate.
  final InstalledPlugin? row;
  final bool userEnabled;

  /// Damaged or needs-update (and, with revocation, locked).
  final PluginState? blocking;

  /// The manifest the scheduler was registered with, null when it is not.
  /// Canonical text: it holds the version (so the bundle's path), the bundle
  /// hash, the permissions and all else a [PluginBundle] is made from.
  String? registeredManifest;

  PluginState get state =>
      blocking ??
      (userEnabled ? const PluginEnabled() : const PluginDisabledByUser());
}

/// The state of every installed plugin, the enable/disable operations, and
/// the [GatewayPluginDirectory] the gateway reads. See the library
/// documentation.
final class PluginStateService implements GatewayPluginDirectory {
  PluginStateService({
    required this.store,
    required this.layout,
    required this.scheduler,
    this.hostApi = hostSupportedApi,
    this.revocation,
  });

  final InstalledPluginStore store;
  final InstallLayout layout;
  final PluginScheduler scheduler;

  /// The plugin API this app supports.
  final HostApiSupport hostApi;

  /// Revocation (task 5.7); null checks none.
  final RevocationPolicy? revocation;

  final _entries = <String, _Entry>{};
  final _disabling = <String>{};

  /// Plugins whose new version waits for the old one's running call: what new
  /// calls are checked against.
  final _replacing = <String, _Entry>{};
  final _changes = StreamController<PluginStateChange>.broadcast();
  Future<void> _tail = Future.value();

  /// State changes, in order (for the management list).
  Stream<PluginStateChange> get changes => _changes.stream;

  // -------------------------------------------------------------------------
  // Reads.

  /// The state of [pluginId], or null when it is not known.
  PluginState? stateOf(String pluginId) => _entries[pluginId]?.state;

  /// The status of [pluginId], or null when it is not known.
  PluginStatus? statusOf(String pluginId) {
    final entry = _entries[pluginId];
    return entry == null ? null : _status(pluginId, entry);
  }

  /// The verified manifest of [pluginId]'s install record as last
  /// evaluated, or null when it is not known or its record does not
  /// validate. A synchronous lookup for the services that need one (sign-in
  /// domains, settings declarations).
  PluginManifest? manifestOf(String pluginId) =>
      _entries[pluginId]?.row?.manifest;

  /// The websites [pluginId] may contact now ([InstalledPlugin.allowlist]), or
  /// null when it is not known or its record does not validate. Never a copy
  /// that could be old: ask again for each request.
  DomainAllowlist? allowlistOf(String pluginId) =>
      (_replacing[pluginId] ?? _entries[pluginId])?.row?.allowlist;

  /// Every known plugin, by id.
  List<PluginStatus> all() => [
    for (final id in _entries.keys.toList()..sort()) _status(id, _entries[id]!),
  ];

  PluginStatus _status(String id, _Entry e) => PluginStatus(
    pluginId: id,
    state: _disabling.contains(id) && e.state is PluginEnabled
        ? const PluginDisabledByUser()
        : e.state,
    userEnabled: e.userEnabled && !_disabling.contains(id),
    version: e.row?.version,
    name: e.row?.manifest.name,
    suspension: scheduler.suspensionOf(id),
  );

  /// The gateway's view, read before every call.
  @override
  GatewayPlugin? plugin(String pluginId) {
    final e = _replacing[pluginId] ?? _entries[pluginId];
    if (e == null) return null;
    final row = e.row;
    final state = e.state;
    final off = _disabling.contains(pluginId) || !state.canRun;
    final reason = switch (state) {
      PluginNeedsUpdate() => 'needs-update',
      PluginInstallDamaged() => 'damaged',
      PluginLocked() => 'revoked',
      PluginRevocationUnverified() => 'revocation-unverified',
      PluginDisabledByUser() || PluginEnabled() => null,
    };
    if (row == null) {
      return GatewayPlugin(
        pluginId: pluginId,
        capabilities: const {},
        allowlist: DomainAllowlist.parse(const []),
        enabled: false,
        disabledReason: reason,
      );
    }
    return row.toGatewayPlugin(enabled: !off, disabledReason: reason);
  }

  // -------------------------------------------------------------------------
  // Startup and after installs.

  /// Evaluates every installed plugin (after the installer's `recover()`):
  /// registers the enabled, compatible, intact ones with the scheduler,
  /// unregisters the rest, forgets plugins whose row is gone, and reports
  /// the state of each by id.
  Future<Map<String, PluginState>> reconcile() => _locked(() async {
    final ids = {for (final (id, _) in await store.idsAndVersions()) id};
    for (final gone
        in _entries.keys.where((id) => !ids.contains(id)).toList()) {
      await _forget(gone);
    }
    for (final id in ids.toList()..sort()) {
      await _apply(id);
    }
    return {
      for (final id in _entries.keys.toList()..sort()) id: _entries[id]!.state,
    };
  });

  /// Re-evaluates [pluginId] after an install, update or removal: registers,
  /// replaces or unregisters it with the scheduler to match, and returns its
  /// state (null when it is no longer installed). A plugin that was needs-update
  /// becomes enabled again here once a compatible version is installed.
  Future<PluginState?> refresh(String pluginId) => _locked(() async {
    if (!await store.contains(pluginId)) {
      await _forget(pluginId);
      return null;
    }
    await _apply(pluginId);
    return _entries[pluginId]?.state;
  });

  // -------------------------------------------------------------------------
  // The user's switch.

  /// Switches [pluginId] off. See the library documentation for the order:
  /// the gateway refuses new calls at once, the choice is persisted, then
  /// the plugin's queued and running calls are cancelled and its runtime is
  /// torn down before this completes. Idempotent.
  Future<DisableOutcome> disable(String pluginId) {
    if (!_entries.containsKey(pluginId)) {
      return Future.value(const PluginUnknown());
    }
    _disabling.add(pluginId); // synchronous: see the library documentation
    return _locked(() async {
      try {
        return await _disable(pluginId);
      } finally {
        _disabling.remove(pluginId);
      }
    });
  }

  Future<DisableOutcome> _disable(String id) async {
    final entry = _entries[id];
    if (entry == null) return const PluginUnknown();
    if (!await store.setEnabled(id, enabled: false)) {
      await _forget(id);
      return const PluginUnknown();
    }
    // Persisted. No await from here to the scheduler call.
    final next = _Entry(
      row: entry.row,
      userEnabled: false,
      blocking: entry.blocking,
    );
    _entries[id] = next;
    final unregister = scheduler.pluginIds.contains(id)
        ? scheduler.remove(id)
        : Future<void>.value();
    await unregister;
    _publish(id);
    return entry.userEnabled ? const Disabled() : const AlreadyDisabled();
  }

  /// Switches [pluginId] on, only from the user-disabled state: a plugin
  /// that needs an update, is damaged or is locked is refused with
  /// [EnableRefused] and its switch is left as it was. The plugin is
  /// registered with the scheduler (its runtime loads at the first call)
  /// before the gateway can see it enabled.
  Future<EnableOutcome> enable(String pluginId) => _locked(() async {
    if (!_entries.containsKey(pluginId)) return const PluginUnknown();
    final fresh = await _evaluate(pluginId);
    if (fresh == null) {
      await _forget(pluginId);
      return const PluginUnknown();
    }
    final blocking = fresh.blocking;
    if (blocking != null) {
      await _install(pluginId, fresh);
      return EnableRefused(blocking);
    }
    final registered = scheduler.pluginIds.contains(pluginId);
    if (fresh.userEnabled && registered) {
      await _install(pluginId, fresh);
      return const AlreadyEnabled();
    }
    final wasEnabled = fresh.userEnabled;
    if (!wasEnabled && !await store.setEnabled(pluginId, enabled: true)) {
      await _forget(pluginId);
      return const PluginUnknown();
    }
    await _install(pluginId, _Entry(row: fresh.row, userEnabled: true));
    return wasEnabled ? const AlreadyEnabled() : const Enabled();
  });

  /// Records the user's choice to let [pluginId] contact any website, or takes
  /// it back, and makes it take effect: once this completes, every request that
  /// starts follows it. The change is published like an update's, so requests
  /// of `host.fetch` that are running on the old list are aborted. False when
  /// nothing was recorded ([InstalledPluginStore.setAnyWebsite]).
  Future<bool> setAnyWebsite(String pluginId, {required bool allowed}) =>
      _locked(() async {
        final done = await store.setAnyWebsite(pluginId, allowed: allowed);
        if (done) await _apply(pluginId);
        return done;
      });

  /// Stops the service's stream. The scheduler is the caller's.
  Future<void> dispose() async {
    await _locked(() async {});
    await _changes.close();
  }

  // -------------------------------------------------------------------------
  // Internals.

  Future<T> _locked<T>(Future<T> Function() body) {
    final done = Completer<T>();
    final previous = _tail;
    _tail = done.future.then<void>((_) {}, onError: (_) {});
    previous.then((_) async {
      try {
        done.complete(await body());
      } on Object catch (e, s) {
        done.completeError(e, s);
      }
    });
    return done.future;
  }

  /// Reads the row and the checks for [id]; null when no row exists.
  Future<_Entry?> _evaluate(String id) async {
    final InstalledPlugin? row;
    try {
      row = await store.byId(id);
    } on InstalledPluginCorruptionException {
      return _Entry(
        row: null,
        userEnabled: false,
        blocking: const PluginInstallDamaged('record-invalid'),
      );
    }
    if (row == null) return null;
    return _Entry(
      row: row,
      userEnabled: row.enabled,
      blocking: await _derive(row),
    );
  }

  /// The blocking state of [row], by precedence, or null.
  Future<PluginState?> _derive(InstalledPlugin row) async {
    final files = await store.checkFiles(row, layout);
    if (files is InstalledFilesDamaged) {
      return PluginInstallDamaged(switch (files.problem) {
        InstalledFilesProblem.missing => 'missing',
        InstalledFilesProblem.unexpectedEntry => 'unexpected-entry',
        InstalledFilesProblem.hashMismatch => 'hash-mismatch',
      });
    }
    switch (await revocation?.evaluate(row)) {
      case RevocationLocked(:final lock):
        return PluginLocked(lock);
      case RevocationUnverified():
        return const PluginRevocationUnverified();
      case null:
        break;
    }
    return switch (checkApiCompatibility(
      row.manifest.apiVersion,
      host: hostApi,
    )) {
      ApiCompatible() => null,
      ApiIncompatible(:final error) => PluginNeedsUpdate(
        error.code == PackageErrorCode.packageApiTooNew
            ? NeedsUpdateKind.appTooOld
            : NeedsUpdateKind.pluginTooOld,
        error,
      ),
    };
  }

  Future<void> _apply(String id) async {
    final fresh = await _evaluate(id);
    if (fresh == null) {
      await _forget(id);
      return;
    }
    await _install(id, fresh);
  }

  /// Makes the scheduler match [next] and publishes it as the state.
  Future<void> _install(String id, _Entry next) async {
    final previous = _entries[id];
    final row = next.row;
    final registered = scheduler.pluginIds.contains(id);
    if (next.state is PluginEnabled && row != null) {
      final manifest = row.canonicalManifest;
      next.registeredManifest = manifest;
      if (!registered) {
        await scheduler.register(row.toBundle(layout));
      } else if (previous?.registeredManifest != manifest) {
        _replacing[id] = next;
        try {
          await scheduler.replace(
            row.toBundle(layout),
            onSwitched: () => _show(id, next),
          );
        } finally {
          _replacing.remove(id);
        }
      }
    } else if (registered) {
      // Visible to the gateway before the teardown starts (a revoked plugin
      // takes no new call while its running one is stopped).
      _entries[id] = next;
      await scheduler.remove(id);
      _publishChange(id, previous, next);
      return;
    }
    if (!identical(_entries[id], next)) _show(id, next);
  }

  /// Makes [next] the entry of [id] and publishes what changed.
  void _show(String id, _Entry next) {
    final previous = _entries[id];
    _entries[id] = next;
    _publishChange(id, previous, next);
  }

  void _publishChange(String id, _Entry? previous, _Entry next) {
    if (previous == null ||
        previous.state != next.state ||
        previous.userEnabled != next.userEnabled ||
        previous.row?.anyWebsiteAllowed != next.row?.anyWebsiteAllowed ||
        previous.row?.canonicalManifest != next.row?.canonicalManifest) {
      _publish(id);
    }
  }

  Future<void> _forget(String id) async {
    if (scheduler.pluginIds.contains(id)) await scheduler.remove(id);
    if (_entries.remove(id) != null && !_changes.isClosed) {
      _changes.add(PluginStateChange(id, null));
    }
  }

  void _publish(String id) {
    final entry = _entries[id];
    if (entry != null && !_changes.isClosed) {
      _changes.add(PluginStateChange(id, _status(id, entry)));
    }
  }
}
