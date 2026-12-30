/// Plugin removal (task 5.9 of add-plugin-runtime; plugin-management spec,
/// "Remove wipes plugin data", "Remove keeps downloaded books", "Remove while
/// offline", "Removed bundled plugin can be restored"; design D9).
///
/// Removal is the user's guarantee that a plugin and everything it stored are
/// gone: a token left in the keychain, a cookie, a pin or a file is a privacy
/// defect and, on iOS (which keeps keychain items across an app reinstall),
/// could be inherited by a later plugin with the same id.
///
/// **Order.** [PluginRemover.remove]:
///
/// 1. *Bounded sign-out*, outside the install lock (so a slow store does not
///    stall other installs): when the plugin declares `account` and is not
///    known to be signed out, `PluginAccountService.signOut` runs while the
///    plugin can still run, bounded by [signOutBound] (the watchdog's call
///    deadline plus a grace). Offline, an error, a timeout, a suspended,
///    disabled or damaged plugin: the remote sign-out is reported
///    ([RemoteSignOut]) and removal goes on. Nothing is wiped before this.
/// 2. Under the install root's lock (shared with every installer, so removal
///    cannot interleave with an install or update of the id):
///    a. a *tombstone* `removals/<id>` is written (atomically, fsynced) with
///       the install time of the row;
///    b. the install row and the key pin are deleted in ONE transaction: the
///       row is the commit point of "uninstalled", a plugin is only ever
///       loaded from its row;
///    c. the plugin is unpublished from the gateway directory, its runtime is
///       stopped (running and queued calls fail, the worker exits) and the
///       account service forgets it (in-flight results are discarded);
///    d. every wipe of [wipes] runs, each even when an earlier one failed
///       (secure storage first, logs last);
///    e. `plugins/<id>/` is deleted;
///    f. the tombstone is deleted, only when every step succeeded.
///
/// **Crash and failure argument.** Before (a) nothing but the remote
/// sign-out has happened: the plugin is installed. After (a) and before (b)
/// the row exists and so does the tombstone; [PluginRemover
/// .finishPendingRemovals] (run at startup, before plugins are registered)
/// completes the removal. After (b) the plugin cannot be loaded (no row; its
/// files are residue that `PluginInstaller.recover` also deletes), and the
/// tombstone makes the next start redo (c) to (e), all idempotent. A wipe or
/// file deletion that fails leaves the tombstone: the plugin is uninstalled
/// and stopped, [RemovedWithLeftovers] names what is left, and
/// [PluginRemover.finishPendingRemovals] retries it at every start. A
/// half-removed plugin therefore never loads, and a leftover is never
/// forgotten. The tombstone is a file, not a table, so removal needs no
/// schema change and survives a database that fails.
///
/// **Stale tombstones.** The tombstone stores the row's `installed_at_us`.
/// If a row with another install time exists when it is read, the id was
/// installed afresh after the removal (the installer refuses that while the
/// tombstone exists, task 5.30, so only an older build could have done it); the tombstone is dropped as
/// [RemoveSuperseded] and the new install is never wiped.
///
/// **Kept.** Downloaded books are library data: removal never touches the
/// library's own tables (`items.source_id` keeps the plugin id as a label)
/// and the host-owned content keys `golpo.book.<id>.key`. The bundled
/// package and the bundled-seeding marker (task 5.5) are not touched either,
/// so a removed bundled plugin is restored only by "Restore built-in
/// plugins", with empty stores.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart' show UpdateKind, Variable;
import 'package:golpo_core/golpo_core.dart';

import '../enrichment/book_metadata_store.dart';
import '../gateway/account_service.dart';
import '../gateway/credit_ledger.dart';
import '../gateway/gateway_result.dart';
import '../gateway/progress_sync.dart';
import '../logging/log_store.dart';
import '../logging/secret_registry.dart';
import '../policy.dart';
import '../runtime/plugin_scheduler.dart';
import '../services/plugin_cookie_jar.dart';
import '../services/plugin_settings_service.dart';
import '../services/plugin_storage_service.dart';
import '../services/secret_settings_store.dart';
import '../services/secure_storage_service.dart';
import '../trust/trust_store.dart';
import 'install_layout.dart';
import 'installed_plugins.dart';
import 'installer.dart';
import 'update_check_store.dart' show pluginUpdateChecksTable;

/// One store [PluginRemover] wipes for a removed plugin. [name] is host-made
/// and shown in the report; [wipe] must be idempotent and may throw.
final class RemovalWipe {
  const RemovalWipe(this.name, this.wipe);

  final String name;
  final Future<void> Function(String pluginId) wipe;
}

/// The wipes of every per-plugin store, in the order they run: secure
/// storage first (the worst thing to leave), logs last (so nothing logged
/// while wiping survives). A store added later is one more entry here (and a
/// failing completeness test until it is).
List<RemovalWipe> standardWipes({
  required PluginSecureStorageService secureStorage,
  required PluginStorageService storage,
  required PluginCookieStore cookies,
  required PluginSettingsStore settings,
  required PluginLogStore logs,
  ProgressSyncState? progressSync,
  SecretSettingsStore? secretSettings,
  SecretRegistry? secrets,
  CreditLedger? credits,
  SuspensionStore? suspensions,
  LibraryBookMetadataStore? bookMetadata,
}) => [
  RemovalWipe(removeStepSecureStorage, secureStorage.deleteForPlugin),
  if (secretSettings != null)
    RemovalWipe(removeStepSecretSettings, secretSettings.deleteAll),
  RemovalWipe(removeStepStorage, (id) async {
    await storage.deleteForPlugin(id);
  }),
  RemovalWipe(removeStepCookies, (id) async {
    await cookies.deleteForPlugin(id);
  }),
  RemovalWipe(removeStepSettings, settings.deleteForPlugin),
  if (progressSync != null)
    RemovalWipe(removeStepProgressSync, progressSync.deleteForPlugin),
  if (secrets != null)
    RemovalWipe(removeStepSecrets, (id) async => secrets.clearPlugin(id)),
  if (credits != null) RemovalWipe(removeStepCreditLedger, credits.forget),
  if (suspensions != null)
    RemovalWipe(removeStepSuspension, suspensions.remove),
  if (bookMetadata != null)
    RemovalWipe(removeStepBookMetadata, bookMetadata.deleteForPlugin),
  RemovalWipe(removeStepLogs, logs.deleteForPlugin),
];

const String removeStepSecureStorage = 'secure-storage';
const String removeStepSecretSettings = 'secret-settings';
const String removeStepStorage = 'key-value-storage';
const String removeStepCookies = 'cookies';
const String removeStepSettings = 'settings';
const String removeStepProgressSync = 'progress-sync-state';
const String removeStepSecrets = 'secret-registry';
const String removeStepCreditLedger = 'credit-ledger';
const String removeStepSuspension = 'suspension';
const String removeStepBookMetadata = 'book-metadata';
const String removeStepLogs = 'logs';
const String removeStepRuntime = 'runtime';
const String removeStepFiles = 'files';
const String removeStepTombstone = 'tombstone';

/// How the remote sign-out went.
enum RemoteSignOut {
  /// Not attempted: no account capability, known signed out, damaged record
  /// or no account service.
  notNeeded,

  /// The plugin's `signOut` completed.
  done,

  /// The plugin's `signOut` failed (offline, error, suspended, disabled,
  /// missing entry point...): the store session may still be valid there.
  failed,

  /// It did not finish within the bound.
  timedOut;

  /// Whether the user should be told the store session could not be signed
  /// out remotely ("Remove while offline").
  bool get remoteSessionMayRemain => this == failed || this == timedOut;
}

/// The result of one step.
final class RemoveStepResult {
  const RemoveStepResult(this.name, {this.problem});

  final String name;

  /// The type of the exception that stopped the step (never its message,
  /// which could carry a secret); null when it succeeded.
  final String? problem;

  bool get ok => problem == null;

  @override
  String toString() => ok ? '$name: ok' : '$name: failed ($problem)';
}

/// What happened, step by step.
final class RemoveReport {
  RemoveReport({
    required this.signOut,
    this.signOutError,
    List<String> signOutFailedWipes = const [],
    required List<RemoveStepResult> steps,
  }) : signOutFailedWipes = List.unmodifiable(signOutFailedWipes),
       steps = List.unmodifiable(steps);

  final RemoteSignOut signOut;

  /// Why the plugin's own `signOut` failed ([RemoteSignOut.failed]).
  final GatewayErrorCode? signOutError;

  /// Sign-out wipers of the account service that threw (the removal wipes
  /// run again afterwards).
  final List<String> signOutFailedWipes;

  /// Row, runtime, every wipe, files and tombstone, in order.
  final List<RemoveStepResult> steps;

  /// The steps that failed.
  List<String> get failedSteps => [
    for (final s in steps)
      if (!s.ok) s.name,
  ];

  @override
  String toString() => 'RemoveReport(signOut: ${signOut.name}, steps: $steps)';
}

/// The result of [PluginRemover.remove] and of each pending removal.
sealed class RemoveOutcome {
  const RemoveOutcome(this.pluginId);

  final String pluginId;
}

/// Uninstalled and every store is clean.
final class Removed extends RemoveOutcome {
  const Removed(super.pluginId, this.report);

  final RemoveReport report;

  @override
  String toString() => 'Removed($pluginId, ${report.signOut.name})';
}

/// Uninstalled and stopped, but [RemoveReport.failedSteps] could not finish;
/// [PluginRemover.finishPendingRemovals] retries them at the next start (or
/// call it now).
final class RemovedWithLeftovers extends RemoveOutcome {
  const RemovedWithLeftovers(super.pluginId, this.report);

  final RemoveReport report;

  @override
  String toString() => 'RemovedWithLeftovers($pluginId, ${report.failedSteps})';
}

/// There is no install record for the id and nothing pending.
final class RemoveNotInstalled extends RemoveOutcome {
  const RemoveNotInstalled(super.pluginId);
}

/// Nothing was removed (the id is not a path segment, or the tombstone or
/// the install row could not be written): the plugin stays installed.
final class RemoveFailed extends RemoveOutcome {
  const RemoveFailed(super.pluginId, this.step, this.problem);

  final String step;
  final String problem;

  @override
  String toString() => 'RemoveFailed($pluginId, $step, $problem)';
}

/// A pending tombstone was dropped because the id was installed afresh since
/// (the new install is untouched).
final class RemoveSuperseded extends RemoveOutcome {
  const RemoveSuperseded(super.pluginId);
}

/// The points between steps, for crash-injection tests.
enum RemoveStage {
  signedOut,
  tombstoned,
  rowDeleted,
  stopped,
  wiped,
  filesDeleted,
}

/// Observes removal between steps ([detail]: the wipe's name for
/// [RemoveStage.wiped]). An exception propagates out of the removal, which
/// is how tests model a crash; production code passes none.
typedef RemoveStageObserver = Future<void> Function(
  RemoveStage stage,
  String? detail,
);

/// Removes plugins. See the library documentation.
final class PluginRemover {
  PluginRemover({
    required LibraryDatabase db,
    required Directory root,
    required this.trustStore,
    required this.scheduler,
    required this.wipes,
    this.accounts,
    this.unpublish,
    Duration? signOutBound,
    this.onStage,
  }) : _db = db,
       layout = InstallLayout(root),
       installed = InstalledPluginStore(db),
       signOutBound =
           signOutBound ??
           pluginCallDeadlineFor('signOut') + removeSignOutGrace;

  final LibraryDatabase _db;
  final InstallLayout layout;
  final InstalledPluginStore installed;

  /// The pins (the pin of a removed plugin is deleted with its row).
  final TrustStore trustStore;

  /// The runtimes (stopped on removal).
  final PluginScheduler scheduler;

  /// The stores wiped, in order ([standardWipes]).
  final List<RemovalWipe> wipes;

  /// Runs the remote sign-out and forgets the cached account; null: no
  /// remote sign-out.
  final PluginAccountService? accounts;

  /// Takes the plugin out of the gateway's directory (so the gateway refuses
  /// it from then on); the app passes its directory's remove.
  final void Function(String pluginId)? unpublish;

  /// How long the remote sign-out may take.
  final Duration signOutBound;

  /// Crash-injection seam for tests.
  final RemoveStageObserver? onStage;

  final _removing = <String, Future<RemoveOutcome>>{};

  /// Whether a removal of [pluginId] is running in this remover.
  bool isRemoving(String pluginId) => _removing.containsKey(pluginId);

  /// Whether a removal of [pluginId] began and did not finish (a tombstone
  /// exists). An installer must not install the id while this is true:
  /// call [finishPendingRemovals] first.
  Future<bool> isPending(String pluginId) => layout.isRemovalPending(pluginId);

  /// Ids with a pending removal, sorted.
  Future<List<String>> pendingIds() async {
    final dir = _removalsDir;
    if (!await dir.exists()) return const [];
    final ids = <String>[];
    await for (final e in dir.list(followLinks: false)) {
      final name = baseNameOf(e.path);
      if (e is File && installPathSegmentProblem(name) == null) ids.add(name);
    }
    return ids..sort();
  }

  /// Removes [pluginId]; never throws for an expected failure (a thrown
  /// [onStage] exception excepted). Concurrent calls for one id share one
  /// removal.
  Future<RemoveOutcome> remove(String pluginId) {
    final running = _removing[pluginId];
    if (running != null) return running;
    final future = _remove(pluginId).whenComplete(() {
      _removing.remove(pluginId);
    });
    return _removing[pluginId] = future;
  }

  /// Completes every removal that began and did not finish: run it at
  /// startup, before plugins are registered from their rows. Idempotent.
  Future<List<RemoveOutcome>> finishPendingRemovals() async {
    final outcomes = <RemoveOutcome>[];
    for (final id in await pendingIds()) {
      final running = _removing[id];
      if (running != null) {
        outcomes.add(await running);
        continue;
      }
      final future =
          runUnderInstallLock(
            layout,
            () => _destroy(id, signOut: const _SignOut.none(), resume: true),
          ).whenComplete(() {
            _removing.remove(id);
          });
      _removing[id] = future;
      outcomes.add(await future);
    }
    return outcomes;
  }

  // -------------------------------------------------------------------------

  Directory get _removalsDir => layout.removalsDir;

  File _tombstone(String id) => layout.removalTombstone(id);

  Future<RemoveOutcome> _remove(String id) async {
    if (installPathSegmentProblem(id) != null) {
      return RemoveFailed(id, 'id', 'not a plugin id');
    }
    final hasRow = await installed.contains(id);
    if (!hasRow && !await _tombstone(id).exists()) {
      return RemoveNotInstalled(id);
    }
    final signOut = hasRow ? await _signOut(id) : const _SignOut.none();
    await _observe(RemoveStage.signedOut, null);
    return runUnderInstallLock(
      layout,
      () => _destroy(id, signOut: signOut, resume: false),
    );
  }

  Future<_SignOut> _signOut(String id) async {
    final service = accounts;
    InstalledPlugin? plugin;
    try {
      plugin = await installed.byId(id);
    } on InstalledPluginCorruptionException {
      return const _SignOut.none(); // damaged: nothing can run
    }
    if (service == null ||
        plugin == null ||
        !plugin.manifest.capabilities.contains(PluginCapability.account)) {
      return const _SignOut.none();
    }
    try {
      final known = await service.account(id);
      if (known.state == PluginAccountState.signedOut) {
        return const _SignOut.none();
      }
      final result = await service.signOut(id).timeout(signOutBound);
      final error = result.pluginError;
      return _SignOut(
        error == null ? RemoteSignOut.done : RemoteSignOut.failed,
        error: error?.code,
        failedWipes: result.failedWipes,
      );
    } on TimeoutException {
      return const _SignOut(RemoteSignOut.timedOut);
    } on Object {
      return const _SignOut(RemoteSignOut.failed);
    }
  }

  /// Steps 2a to 2f, under the root lock.
  Future<RemoveOutcome> _destroy(
    String id, {
    required _SignOut signOut,
    required bool resume,
  }) async {
    final steps = <RemoveStepResult>[];
    final stamp = await _installedAt(id);
    final tombstone = _tombstone(id);

    if (resume) {
      final recorded = await _readTombstone(tombstone);
      if (stamp != null && recorded != null && recorded != stamp) {
        // Installed afresh since: the new install is not ours to wipe.
        await _deleteQuietly(tombstone);
        return RemoveSuperseded(id);
      }
    } else if (stamp == null && !await tombstone.exists()) {
      return RemoveNotInstalled(id); // removed while we signed out
    } else {
      try {
        await _writeTombstone(id, stamp ?? 0);
      } on Object catch (e) {
        return RemoveFailed(id, removeStepTombstone, e.runtimeType.toString());
      }
    }
    await _observe(RemoveStage.tombstoned, null);

    try {
      await _db.transaction(() async {
        await _db.customUpdate(
          'DELETE FROM $pluginInstallsTable WHERE plugin_id = ?',
          variables: [Variable<String>(id)],
          updates: const {},
          updateKind: UpdateKind.delete,
        );
        await _db.customUpdate(
          'DELETE FROM $pluginUpdateChecksTable WHERE plugin_id = ?',
          variables: [Variable<String>(id)],
          updates: const {},
          updateKind: UpdateKind.delete,
        );
        await trustStore.removePin(id);
        await endAnyWebsiteChoice(_db, id);
      });
    } on Object catch (e) {
      if (!resume) await _deleteQuietly(tombstone);
      return RemoveFailed(id, 'row', e.runtimeType.toString());
    }
    await _observe(RemoveStage.rowDeleted, null);

    steps.add(
      await _run(removeStepRuntime, () async {
        unpublish?.call(id);
        await scheduler.remove(id);
        await accounts?.forget(id);
      }),
    );
    await _observe(RemoveStage.stopped, null);

    for (final wipe in wipes) {
      steps.add(await _run(wipe.name, () => wipe.wipe(id)));
      await _observe(RemoveStage.wiped, wipe.name);
    }

    steps.add(
      await _run(removeStepFiles, () => deleteEntry(layout.pluginDir(id).path)),
    );
    await _observe(RemoveStage.filesDeleted, null);

    final report = RemoveReport(
      signOut: signOut.result,
      signOutError: signOut.error,
      signOutFailedWipes: signOut.failedWipes,
      steps: steps,
    );
    if (report.failedSteps.isNotEmpty) {
      return RemovedWithLeftovers(id, report);
    }
    final gone = await _run(
      removeStepTombstone,
      () => deleteEntry(tombstone.path),
    );
    if (!gone.ok) {
      return RemovedWithLeftovers(
        id,
        RemoveReport(
          signOut: signOut.result,
          signOutError: signOut.error,
          signOutFailedWipes: signOut.failedWipes,
          steps: [...steps, gone],
        ),
      );
    }
    return Removed(id, report);
  }

  Future<RemoveStepResult> _run(
    String name,
    Future<void> Function() body,
  ) async {
    try {
      await body();
      return RemoveStepResult(name);
    } on Object catch (e) {
      return RemoveStepResult(name, problem: e.runtimeType.toString());
    }
  }

  Future<void> _observe(RemoveStage stage, String? detail) async {
    final observer = onStage;
    if (observer != null) await observer(stage, detail);
  }

  Future<int?> _installedAt(String id) async {
    final rows = await _db
        .customSelect(
          'SELECT installed_at_us FROM $pluginInstallsTable '
          'WHERE plugin_id = ?',
          variables: [Variable<String>(id)],
        )
        .get();
    if (rows.isEmpty) return null;
    final v = rows.single.data['installed_at_us'];
    return v is int ? v : 0;
  }

  Future<void> _writeTombstone(String id, int stamp) async {
    await ensurePrivateDirectory(_removalsDir);
    final temp = File(
      '${_removalsDir.path}${Platform.pathSeparator}'
      '.tmp-${Random.secure().nextInt(1 << 32).toRadixString(16)}',
    );
    try {
      await temp.writeAsString('v1 $stamp\n', flush: true);
      await temp.rename(_tombstone(id).path);
    } on Object {
      await _deleteQuietly(temp);
      rethrow;
    }
  }

  Future<int?> _readTombstone(File file) async {
    try {
      final parts = (await file.readAsString()).trim().split(' ');
      return parts.length == 2 && parts[0] == 'v1'
          ? int.tryParse(parts[1])
          : null;
    } on Object {
      return null;
    }
  }
}

final class _SignOut {
  const _SignOut(this.result, {this.error, this.failedWipes = const []});

  const _SignOut.none() : this(RemoteSignOut.notNeeded);

  final RemoteSignOut result;
  final GatewayErrorCode? error;
  final List<String> failedWipes;
}

Future<void> _deleteQuietly(File file) async {
  try {
    await deleteEntry(file.path);
  } on FileSystemException {
    // Best effort.
  }
}
