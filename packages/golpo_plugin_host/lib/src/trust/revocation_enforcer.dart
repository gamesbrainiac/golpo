/// Applying revocations to installed plugins, and the startup sequence
/// (task 5.7 of add-plugin-runtime; design D9 "Revocation (v1)").
///
/// **Startup sequence** ([startPluginHost]; the app wires exactly this, and
/// no plugin is registered with the scheduler before step 4):
///
/// 1. `installer.recover()`: finish or roll back interrupted installs.
/// 2. `remover.finishPendingRemovals()`: finish interrupted removals.
/// 3. `RevocationService.load(shippedBytes)`: verify the shipped list
///    against the first-party keys, keep the last good one on failure.
/// 4. `PluginStateService.reconcile()`: derive every plugin's state
///    (damaged, locked by revocation, needs update, disabled, enabled) and
///    register only the enabled ones. A revoked plugin is never registered,
///    so none of its entry points can run; with no verified list at all
///    every plugin is blocked ([PluginRevocationUnverified]) rather than
///    run unchecked.
/// 5. Subscribe to `RevocationService.changes`: when a later load changes
///    the list, `reconcile()` runs again and the plugins that became
///    revoked are stopped immediately (the same teardown as `disable`).
///
/// Steps 3 to 5 are [RevocationEnforcer.start].
library;

import 'dart:async';

import '../install/installer.dart';
import '../install/plugin_state.dart';
import '../install/remove.dart';
import 'revocation_service.dart';

/// Loads the shipped list, applies it to every installed plugin and keeps
/// applying list changes. See the library documentation.
final class RevocationEnforcer {
  RevocationEnforcer({
    required this.revocation,
    required this.state,
    this.onError,
  });

  final RevocationService revocation;

  /// The state service, which must have been built with a `revocation`
  /// policy over the same [revocation] service.
  final PluginStateService state;

  /// Called when re-applying a changed list failed (the plugins keep the
  /// state they had; the next load tries again).
  final void Function(Object error, StackTrace stack)? onError;

  StreamSubscription<RevocationSnapshot>? _subscription;
  Future<void> _tail = Future<void>.value();

  /// Loads [shipped] (null: the asset could not be read), applies it to
  /// every installed plugin and starts following list changes. Returns the
  /// load result and the state of each plugin by id.
  Future<RevocationStart> start(List<int>? shipped) async {
    await _subscription?.cancel();
    final loaded = await revocation.load(shipped);
    final states = await state.reconcile();
    _subscription = revocation.changes.listen((_) => _reapply());
    return RevocationStart(loaded, states);
  }

  /// Re-applies the list in force now (after `load` was called elsewhere,
  /// for example by a later check). Completes when every plugin that must
  /// stop has stopped.
  Future<void> apply() {
    _reapply();
    return settled;
  }

  /// Completes when the re-application started by the latest list change
  /// has finished.
  Future<void> get settled => _tail;

  void _reapply() {
    _tail = _tail.then((_) async {
      try {
        await state.reconcile();
      } on Object catch (e, s) {
        onError?.call(e, s);
      }
    });
  }

  /// Stops following list changes.
  Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
    await _tail;
  }
}

/// What [RevocationEnforcer.start] did.
final class RevocationStart {
  const RevocationStart(this.load, this.states);

  /// The list load (failures are for the app log).
  final RevocationLoadResult load;

  /// The state of every installed plugin after applying the list.
  final Map<String, PluginState> states;
}

/// The documented startup sequence of the plugin host. Nothing is
/// registered with the scheduler before the revocation list has been loaded
/// and applied. [shippedList] is the bytes of the shipped `revoked.json`
/// (null when it cannot be read).
Future<RevocationStart> startPluginHost({
  required PluginInstaller installer,
  required PluginRemover remover,
  required RevocationEnforcer enforcer,
  required List<int>? shippedList,
}) async {
  await installer.recover();
  await remover.finishPendingRemovals();
  return enforcer.start(shippedList);
}
