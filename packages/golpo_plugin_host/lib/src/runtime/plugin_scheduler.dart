/// The plugin call scheduler (task 2.8 of add-plugin-runtime; plugin-sandbox
/// spec, "Concurrency per plugin", "Crash containment", "Cancellation").
///
/// [PluginScheduler] owns one [PluginRuntime] per installed plugin id and is
/// the only way callers invoke plugin entry points:
///
/// - **Serial per plugin.** One call runs at a time; while it runs (loading
///   included) up to [pluginMaxQueuedCalls] more wait in FIFO order, and a
///   further call is refused at once with [PluginRateLimited] (reason
///   `queue-full`) without touching the runtime. So the spec's "6 calls
///   while the first is running" are 1 running, 4 queued and the 6th
///   refused.
/// - **Deadlines.** A call's wall-clock deadline (the watchdog's, inside the
///   runtime) starts when the call starts running; queued time does not
///   count against it. Queued time is bounded separately by
///   [pluginQueueWaitLimit] ([PluginRateLimited] reason `queue-wait`),
///   which keeps running while the running call's deadline is paused for
///   a host-owned sheet (task 2.19): the design pauses only that call's
///   deadline, and a queue behind a sheet must not grow or wait unbounded.
/// - **Concurrent across plugins.** Each runtime has its own worker isolate
///   and queue; nothing here waits on another plugin. There is no global cap
///   on concurrent calls (the spec gives none); the cap of 6 loaded
///   runtimes is enforced here, see below.
/// - **Idle unload.** A runtime that stayed ready with nothing running or
///   queued for [pluginIdleUnloadAfter] since its last use is unloaded (one
///   timer per runtime on the injected clock); a call resets that, and a
///   call arriving as the unload starts reloads and runs. Storage persists;
///   in-memory plugin globals do not. An unload is not a fault and leaves
///   the fault window and suspensions alone.
/// - **Loaded cap.** At most [pluginMaxLoadedRuntimes] runtimes hold a
///   worker (loading, ready or busy; suspended and unloaded ones do not).
///   A plugin that needs to load while the cap is reached first evicts the
///   least recently used idle runtime. When none is idle, its call keeps
///   waiting in its own plugin's queue (so [pluginQueueWaitLimit] still
///   bounds it, with `queue-wait`) until a slot frees. Plugins wait for a
///   slot in FIFO order of their arrival, so none is starved.
/// - **Making room** (design D17 of add-search-and-downloads). When the first
///   waiting plugin has waited [pluginPlacePatience], the running call that
///   started longest ago, at least [pluginPlacePatience] ago, is put out: it
///   is cancelled and fails with [PluginRateLimited] reason `slot-needed`,
///   which is no fault. One at a time. A plugin with more calls queued gives
///   its slot up between two of them while others wait. Neither happens to a
///   plugin that has a call to keep, running or queued: one bound to a
///   generation (a spend), one that changes the account, one made with
///   `keepsPlace`, or one that asked the user something on a host sheet.
/// - **Fault counting.** Every [PluginFaultEvent] is counted in a sliding
///   [pluginFaultWindow] on the injected clock; the
///   [pluginFaultSuspendThreshold]th suspends the plugin
///   ([SuspensionReason.repeatedFaults]). Faults are every `plugin-fault`
///   of a load or call (limits, timeouts, refused output, runtime errors,
///   missing entry points, uncaught exceptions, as the spec's "Crash
///   containment" lists), including a thrown value that only looks like a
///   taxonomy error (an `Error` with a `code` property) and a
///   `host.PluginError` with code `plugin-fault` or an unknown code. A
///   genuine `host.PluginError` with code `auth-required`, `not-entitled`,
///   `rate-limited` or `network` is not a fault: the runtime turns it into
///   a [PluginReportedError] and never reports it here (task 3.2). Host
///   refusals ([PluginRateLimited]), cancellations, disposal and damaged
///   bundles are not faults either.
/// - **Host API.** Each runtime grants its plugin the host members its
///   verified facts allow ([PluginBundle], `HostApiSurface.grant`); callers
///   do not pass member lists.
/// - **Suspension.** Queued calls fail with [PluginSuspended], a call still
///   running is cancelled with it (the faulting call itself ends with its
///   own fault), new calls are refused with it, the runtime is freed and
///   moved to `suspended`, and the change is published on
///   [suspensionChanges] and to `onSuspended`. Only [resume] (the user
///   re-enables the plugin) ends it; a fault suspension also ends with the
///   app (it is never written to the [SuspensionStore]), a credit-drop
///   suspension is persisted and applies again at the next [register].
///
/// Every future this class returns completes, with a value or a
/// [PluginRuntimeException] (or [ArgumentError] /
/// [JsonUnsupportedObjectError] for a malformed call).
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:golpo_core/golpo_core.dart'
    show PluginGeneration, PluginGenerationCause;

import '../logging/redaction.dart';
import '../logging/secret_registry.dart';
import '../policy.dart';
import '../services/plugin_errors.dart';
import '../services/sign_in_callback.dart';
import 'host_bridge.dart';
import 'plugin_runtime.dart';
import 'runtime_errors.dart';
import 'runtime_state.dart';
import 'watchdog.dart';

/// Lets a caller stop a call it made through [PluginScheduler.call]: a
/// queued call is removed without running; a running one is cancelled
/// through the runtime (its pending host operations are aborted and any late
/// result is discarded). Either way the call fails with
/// [PluginCallCancelled]. Cancelling a finished call does nothing.
final class CallCancellation {
  CallCancellation();

  final _done = Completer<void>();

  bool get isCancelled => _done.isCompleted;

  Future<void> get whenCancelled => _done.future;

  /// Idempotent.
  void cancel() {
    if (!_done.isCompleted) _done.complete();
  }
}

/// A plugin taken out of service.
final class PluginSuspension {
  const PluginSuspension({
    required this.pluginId,
    required this.reason,
    required this.since,
    this.faults = const [],
  });

  final String pluginId;
  final SuspensionReason reason;

  /// When it began (wall-clock time, for the plugin detail screen).
  final DateTime since;

  /// For [SuspensionReason.repeatedFaults]: the faults in the window, oldest
  /// first (for the log). Empty for a suspension read from the store.
  final List<PluginFaultEvent> faults;

  @override
  String toString() => 'PluginSuspension($pluginId, ${reason.wireName})';
}

/// A change of a plugin's suspension: [suspension] is the new one, or null
/// when the plugin was resumed.
final class PluginSuspensionChange {
  const PluginSuspensionChange(this.pluginId, this.suspension);

  final String pluginId;
  final PluginSuspension? suspension;

  bool get resumed => suspension == null;

  @override
  String toString() =>
      'PluginSuspensionChange($pluginId, ${suspension ?? 'resumed'})';
}

/// Where suspensions that survive a restart are kept
/// ([SuspensionReason.survivesRestart]). Plugin-management supplies the
/// Drift-backed store; [InMemorySuspensionStore] serves tests and builds
/// without one.
abstract interface class SuspensionStore {
  /// The stored suspension of [pluginId], or null.
  Future<PluginSuspension?> read(String pluginId);

  /// Records [suspension], replacing any earlier one of its plugin.
  Future<void> write(PluginSuspension suspension);

  /// Forgets the suspension of [pluginId] (resume, removal).
  Future<void> remove(String pluginId);
}

/// A [SuspensionStore] in memory: it lasts as long as the object.
final class InMemorySuspensionStore implements SuspensionStore {
  final _byId = <String, PluginSuspension>{};

  @override
  Future<PluginSuspension?> read(String pluginId) async => _byId[pluginId];

  @override
  Future<void> write(PluginSuspension suspension) async {
    _byId[suspension.pluginId] = PluginSuspension(
      pluginId: suspension.pluginId,
      reason: suspension.reason,
      since: suspension.since,
    );
  }

  @override
  Future<void> remove(String pluginId) async {
    _byId.remove(pluginId);
  }
}

/// What task 2.9 needs to know about one plugin's runtime.
final class PluginRuntimeStatus {
  const PluginRuntimeStatus({
    required this.pluginId,
    required this.state,
    required this.lastUsed,
    required this.queuedCalls,
    required this.idle,
  });

  final String pluginId;
  final PluginRuntimeState state;

  /// When a call last started or ended (or the plugin was registered), on
  /// the scheduler's clock.
  final Duration lastUsed;

  /// Calls waiting behind the running one.
  final int queuedCalls;

  /// Loaded and ready, with no call running or waiting: [unloadIfIdle]
  /// would unload it.
  final bool idle;
}

/// Creates the runtime of [bundle]; it must use [observer] and should
/// measure time on the scheduler's clock. The runtime grants the host
/// members itself, from [bundle].
typedef PluginRuntimeFactory = PluginRuntime Function(
  PluginBundle bundle,
  PluginCallObserver observer,
);

/// See the library documentation.
final class PluginScheduler {
  /// Runtimes are created by [runtimeFactory] (default: a [PluginRuntime]
  /// with the default limits, [hostDispatcher], [logSink], [clock] and
  /// [signInFlavour], the app's flavour; a custom one passes it itself).
  /// [observerFor] gives each plugin's extra call observer (the log, tests);
  /// it sees every event the scheduler sees. [clock] measures queue waits
  /// and the fault window; [wallClock] stamps suspensions. [onSuspended] is
  /// called (on top of [suspensionChanges]) for every suspension.
  /// [secrets] is given to the default runtimes and hides the plugin's
  /// secrets in the faults reported through [reportFault] (a custom
  /// [runtimeFactory] should pass it to its runtimes too: without it a
  /// runtime's error texts get the pattern rules only).
  PluginScheduler({
    HostDispatcher? hostDispatcher,
    PluginLogSink? logSink,
    SecretRegistry? secrets,
    this.observerFor,
    SuspensionStore? store,
    WatchdogClock? clock,
    DateTime Function()? wallClock,
    required SignInFlavour signInFlavour,
    PluginRuntimeFactory? runtimeFactory,
    this.onSuspended,
    this.beforeLoad,
  }) : store = store ?? InMemorySuspensionStore(),
       clock = clock ?? SystemWatchdogClock(),
       _wallClock = wallClock ?? DateTime.now,
       _redactor = SecretRedactor(secrets ?? InMemorySecretRegistry()) {
    _factory =
        runtimeFactory ??
        (bundle, observer) => PluginRuntime(
          bundle,
          hostDispatcher: hostDispatcher,
          logSink: logSink,
          observer: observer,
          clock: this.clock,
          signInFlavour: signInFlavour,
          secrets: secrets,
        );
  }

  final SuspensionStore store;
  final WatchdogClock clock;
  final DateTime Function() _wallClock;
  final SecretRedactor _redactor;

  /// Each plugin's extra call observer, looked up at [register].
  final PluginCallObserver? Function(String pluginId)? observerFor;
  late final PluginRuntimeFactory _factory;

  /// Called for every suspension; must not throw (an exception goes to the
  /// zone).
  final void Function(PluginSuspension suspension)? onSuspended;

  /// Awaited before each load of a plugin's runtime, before any of its code
  /// runs: the app passes `PluginSecureStorageService.preloadSecrets`, so
  /// log redaction knows the plugin's stored secrets first (PLG-307). Must
  /// not throw (an exception fails the call that needed the load).
  final Future<void> Function(String pluginId)? beforeLoad;

  final _slots = <String, _Slot>{};

  /// By plugin id; kept when a plugin is removed, so an installed-again one
  /// goes on counting.
  final _generations = <String, PluginGeneration>{};
  final _generationChanges = StreamController<String>.broadcast();

  /// Plugins waiting for a loaded-runtime slot, in arrival order.
  final _loadWaiters = <_Slot>[];
  var _wake = Completer<void>();
  final _changes = StreamController<PluginSuspensionChange>.broadcast();
  bool _disposed = false;

  /// Suspensions and resumptions, in order (for the management UI and the
  /// log). Closes when the scheduler is disposed.
  Stream<PluginSuspensionChange> get suspensionChanges => _changes.stream;

  /// Rises with every change that makes a plugin another one to a user who
  /// confirmed a spend: [register], [replace], [remove], a call made with
  /// `changesAccount`, and [raiseGeneration].
  PluginGeneration generationOf(String pluginId) =>
      _generations[pluginId] ??
      const PluginGeneration(0, PluginGenerationCause.availability);

  /// The id of each plugin whose generation rose.
  Stream<String> get generationChanges => _generationChanges.stream;

  /// Raises [generationOf] for a [cause] the scheduler does not see itself
  /// (another account seen, a session wiped).
  void raiseGeneration(String pluginId, PluginGenerationCause cause) {
    if (_disposed) return;
    _generations[pluginId] = PluginGeneration(
      generationOf(pluginId).number + 1,
      cause,
    );
    _generationChanges.add(pluginId);
  }

  /// The installed plugin ids.
  Iterable<String> get pluginIds => _slots.keys;

  /// The suspension of [pluginId], or null.
  PluginSuspension? suspensionOf(String pluginId) =>
      _slots[pluginId]?.suspension;

  /// The lifecycle state of [pluginId]'s runtime, or null when it is not
  /// installed.
  PluginRuntimeState? stateOf(String pluginId) =>
      _slots[pluginId]?.runtime.state;

  /// Calls waiting in [pluginId]'s queue (not counting the running one).
  int queuedCalls(String pluginId) => _slots[pluginId]?.queue.length ?? 0;

  /// The wall-clock deadline of [pluginId]'s call [callId] while it runs
  /// (frozen while a host-owned sheet waits for the user, through
  /// `HostRequest.pauseForUser`, task 2.19).
  DeadlineStatus? deadlineOf(String pluginId, int callId) =>
      _slots[pluginId]?.runtime.deadlineOf(callId);

  // -------------------------------------------------------------------------
  // Installed plugins.

  /// Installs [bundle]'s plugin: from now on [call] reaches it. A
  /// suspension kept in [store] (one that survives restarts) applies at
  /// once. Throws [StateError] when the id is already installed (use
  /// [replace]) or the scheduler is disposed. The plugin's host members
  /// follow from [bundle] (its API version, capabilities and permissions).
  Future<void> register(PluginBundle bundle) async {
    _checkOpen();
    final id = bundle.pluginId;
    void checkNew() {
      _checkOpen();
      if (_slots.containsKey(id)) {
        throw StateError('plugin $id is already registered');
      }
    }

    checkNew();
    // Read first: no call may reach the plugin before a stored suspension
    // applies.
    final stored = await store.read(id);
    checkNew();
    final slot = _Slot(id, clock.now)..extra = observerFor?.call(id);
    slot.runtime = _newRuntime(slot, bundle);
    _slots[id] = slot;
    raiseGeneration(id, PluginGenerationCause.availability);
    if (stored != null) {
      _suspend(slot, stored);
      await slot.settled;
    }
  }

  /// Updates an installed plugin to [bundle] (same id). A call running on
  /// the old version finishes there; calls waiting in the queue fail with
  /// [PluginReplaced] (they were made against the old version and are
  /// delivered to neither); calls made from now on run on the new version.
  /// A suspension and the fault window carry over (an update does not
  /// re-enable a paused plugin). Completes when the old runtime is disposed.
  /// The new version's host members follow from [bundle].
  ///
  /// [onSwitched] is called once, synchronously, at the moment between the
  /// two versions: the old one's running call has ended (at once when none
  /// runs) and no call of the new one has started. What the host derives from
  /// the manifest outside the runtime (the network allowlist of `host.fetch`,
  /// the settings and sign-in declarations) is switched there, so neither
  /// version ever runs with the other's. It is not called when the plugin is
  /// removed or the scheduler disposed before that moment.
  Future<void> replace(
    PluginBundle bundle, {
    void Function()? onSwitched,
  }) async {
    _checkOpen();
    final slot = _slots[bundle.pluginId];
    if (slot == null) throw StateError('plugin ${bundle.pluginId} unknown');
    raiseGeneration(slot.id, PluginGenerationCause.updated);
    _failQueue(slot, PluginReplaced(slot.id));
    final old = slot.runtime;
    slot.runtime = _newRuntime(slot, bundle);
    // The old runtime finishes its running call, if any, then goes.
    final running = slot.running;
    if (running != null) {
      slot.onSwitched = onSwitched;
      await running.finished;
    } else {
      onSwitched?.call();
    }
    await old.dispose();
    await _settleRuntime(slot);
  }

  /// Uninstalls [pluginId]: its running call is stopped and fails, like its
  /// queued calls and every later call, with [PluginNotInstalled]; its
  /// runtime is disposed and its stored suspension forgotten. Completes when
  /// the worker has exited. Does nothing for an unknown id.
  Future<void> remove(String pluginId) async {
    final slot = _slots.remove(pluginId);
    if (slot == null) return;
    slot.removed = true;
    raiseGeneration(pluginId, PluginGenerationCause.availability);
    slot.idleTimer?.cancel();
    _failQueue(slot, PluginNotInstalled(pluginId));
    final running = slot.running;
    running?.fail(PluginNotInstalled(pluginId, delivered: running.isDelivered));
    await slot.disposeRuntimes();
    await store.remove(pluginId);
  }

  /// Disposes of every runtime: every pending call fails with
  /// [PluginRuntimeDisposed], later calls too. Completes when every worker
  /// has exited. Idempotent.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    final slots = [..._slots.values];
    _slots.clear();
    const error = PluginRuntimeDisposed();
    for (final slot in slots) {
      slot.removed = true;
      slot.idleTimer?.cancel();
      _failQueue(slot, error);
      slot.running?.fail(error);
    }
    _notify();
    await Future.wait([for (final s in slots) s.disposeRuntimes()]);
    await _changes.close();
    await _generationChanges.close();
  }

  // -------------------------------------------------------------------------
  // Calls.

  /// Calls [entryPoint] of [pluginId] with the JSON-encodable [args] and
  /// completes with the decoded result, or fails with:
  /// [PluginRateLimited] (queue full, or waited too long), [PluginSuspended],
  /// [PluginNotInstalled], [PluginReplaced], [PluginCallCancelled] (through
  /// [cancellation]), [PluginRuntimeDisposed], or what the runtime fails
  /// with ([PluginReportedError] for the plugin's own `auth-required`,
  /// `not-entitled`, `rate-limited` or `network`; [PluginFault] for a
  /// `plugin-fault`; [PluginDamaged]). An undeclared [entryPoint]
  /// ([ArgumentError]) or arguments that are not JSON
  /// ([JsonUnsupportedObjectError]) fail before anything is queued.
  ///
  /// With [generation] the call is made only while [generationOf] is still
  /// that number: it is compared in the same synchronous step that hands the
  /// call to the runtime, however long it was queued or loading; otherwise it
  /// fails with [PluginGenerationChanged] and the plugin never sees it.
  /// [changesAccount] marks a sign-in or sign-out: the generation rises when
  /// it is handed over and again when it ends, before any later call starts.
  /// [keepsPlace] marks a call that must not be put out for a waiting plugin
  /// (a balance read around a spend); one with [generation] or
  /// [changesAccount] never is.
  Future<Object?> call(
    String pluginId,
    String entryPoint, {
    List<Object?> args = const [],
    CallCancellation? cancellation,
    int? generation,
    bool changesAccount = false,
    bool keepsPlace = false,
  }) {
    if (_disposed) return Future.error(const PluginRuntimeDisposed());
    final slot = _slots[pluginId];
    if (slot == null) return Future.error(PluginNotInstalled(pluginId));
    if (!slot.runtime.entryPoints.contains(entryPoint)) {
      return Future.error(
        ArgumentError.value(entryPoint, 'entryPoint', 'not declared'),
      );
    }
    try {
      jsonEncode(args);
    } on Object catch (e) {
      return Future.error(e);
    }
    final suspension = slot.suspension;
    if (suspension != null) {
      return Future.error(PluginSuspended(suspension.reason));
    }
    if (cancellation != null && cancellation.isCancelled) {
      return Future.error(const PluginCallCancelled());
    }
    if (slot.running != null && slot.queue.length >= pluginMaxQueuedCalls) {
      return Future.error(
        const PluginRateLimited(
          RateLimitReason.queueFull,
          retryAfterSeconds: pluginQueueRetryAfterSeconds,
        ),
      );
    }
    final pending = _PendingCall(
      entryPoint,
      List.unmodifiable(args),
      generation: generation,
      changesAccount: changesAccount,
      keepsPlace: keepsPlace || changesAccount || generation != null,
    );
    slot.queue.add(pending);
    pending.queueTimer = clock.timer(pluginQueueWaitLimit, () {
      if (slot.queue.remove(pending)) {
        pending.fail(
          const PluginRateLimited(
            RateLimitReason.queueWait,
            retryAfterSeconds: pluginQueueRetryAfterSeconds,
          ),
        );
        _notify();
      }
    });
    if (cancellation != null) {
      unawaited(cancellation.whenCancelled.then((_) => _cancel(slot, pending)));
    }
    _pump(slot);
    return pending.result;
  }

  void _cancel(_Slot slot, _PendingCall pending) {
    if (pending.isDone) return;
    if (slot.queue.remove(pending)) {
      pending.fail(const PluginCallCancelled());
      _notify();
      return;
    }
    if (!identical(slot.running, pending)) return;
    final callId = pending.callId;
    if (callId != null && pending.runtime!.cancel(callId)) return;
    // Still loading (or the call is just ending): end it now; the pump sees
    // it is done and does not deliver it.
    pending.fail(const PluginCallCancelled());
  }

  /// Runs [slot]'s queue, one call at a time, until it is empty, the plugin
  /// is suspended or removed.
  void _pump(_Slot slot) {
    if (slot.pumping) return;
    slot.idleTimer?.cancel();
    slot.pumping = true;
    unawaited(_drain(slot));
  }

  Future<void> _drain(_Slot slot) async {
    try {
      while (slot.queue.isNotEmpty &&
          !slot.removed &&
          slot.suspension == null) {
        if (slot.runtime.state == PluginRuntimeState.ready &&
            _loadWaiters.isNotEmpty &&
            _loadedCount >= pluginMaxLoadedRuntimes &&
            !_keepsPlace(slot)) {
          // Others wait: this plugin goes behind them. The slot counts as
          // taken until the worker is gone.
          slot.reserved = true;
          await slot.runtime.unload();
          slot.reserved = false;
          _notify();
          continue;
        }
        if (slot.runtime.state == PluginRuntimeState.unloaded) {
          // Needs a worker: wait (still queued, so the queue-wait bound
          // applies) for a loaded-runtime slot.
          if (_loadWaiters.isEmpty && _loadedCount < pluginMaxLoadedRuntimes) {
            // Room and nobody ahead: load in this turn.
            slot.reserved = true;
          } else {
            if (!await _acquireLoadSlot(slot)) continue;
            if (slot.queue.isEmpty || slot.removed || slot.suspension != null) {
              slot.reserved = false;
              _notify();
              continue;
            }
          }
        }
        final pending = slot.queue.removeFirst();
        pending.queueTimer?.cancel();
        pending.startedAt = clock.now;
        slot.running = pending;
        try {
          await _execute(slot, pending);
        } finally {
          slot.running = null;
          slot.reserved = false;
          slot.lastUsed = clock.now;
          // An update waited for this call: the next one runs on the new
          // version.
          final switched = slot.onSwitched;
          slot.onSwitched = null;
          if (!slot.removed) switched?.call();
          pending.markFinished();
          _notify();
        }
      }
    } finally {
      slot.pumping = false;
    }
    await _settleRuntime(slot);
    _armIdleTimer(slot);
  }

  Future<void> _execute(_Slot slot, _PendingCall pending) async {
    final rt = slot.runtime;
    pending.runtime = rt;
    try {
      if (rt.state == PluginRuntimeState.unloaded) {
        final hook = beforeLoad;
        if (hook != null) {
          await hook(slot.id);
          // Cancelled, suspended or removed meanwhile.
          if (pending.isDone) return;
        }
        if (rt.state == PluginRuntimeState.unloaded) await rt.load();
      }
      // Cancelled, suspended or removed while loading.
      if (pending.isDone) return;
      if (pending.changesAccount) {
        raiseGeneration(slot.id, PluginGenerationCause.account);
      }
      // No await between the comparison and the call.
      final now = generationOf(slot.id);
      if (pending.generation != null && pending.generation != now.number) {
        throw PluginGenerationChanged(slot.id, now.cause);
      }
      final future = rt.call(pending.entryPoint, pending.args);
      pending.callId = rt.activeCallId;
      slot.lastUsed = clock.now;
      // From now on it can be put out: a waiting plugin looks again.
      if (_loadWaiters.isNotEmpty) _notify();
      try {
        final result = await future;
        if (pending.changesAccount) {
          raiseGeneration(slot.id, PluginGenerationCause.account);
        }
        pending.succeed(result);
      } on Object {
        // A sign-in that failed may still have stored another session.
        if (pending.changesAccount) {
          raiseGeneration(slot.id, PluginGenerationCause.account);
        }
        rethrow;
      }
    } on Object catch (e) {
      // A PluginRuntimeException; anything else (an ArgumentError for an
      // entry point the new version of an updated plugin dropped) still
      // ends the call with what was thrown.
      pending.fail(e);
    }
  }

  // -------------------------------------------------------------------------
  // Faults and suspension.

  void _onFault(_Slot slot, PluginFaultEvent event) {
    if (slot.removed || slot.suspension != null) return;
    final now = clock.now;
    slot.faults.add((now, event));
    while (slot.faults.isNotEmpty &&
        now - slot.faults.first.$1 >= pluginFaultWindow) {
      slot.faults.removeFirst();
    }
    if (slot.faults.length >= pluginFaultSuspendThreshold) {
      _suspend(
        slot,
        PluginSuspension(
          pluginId: slot.id,
          reason: SuspensionReason.repeatedFaults,
          since: _wallClock(),
          faults: List.unmodifiable([for (final f in slot.faults) f.$2]),
        ),
        // The fault is reported before the faulting call's future
        // completes: that call ends with its own fault.
        faulting: true,
      );
    }
  }

  /// Counts a fault the host detected itself after [entryPoint] returned
  /// (the gateway refusing a result that fails its contract, plugin-host-api
  /// spec "Error taxonomy": a host-detected violation is a `plugin-fault`)
  /// like a fault of the runtime: it enters the sliding window, may suspend
  /// the plugin, and reaches the plugin's observer. Does nothing for an
  /// unknown, removed or already suspended plugin. The fault's texts are
  /// redacted first, like a runtime's (PLG-421).
  void reportFault(String pluginId, PluginFault fault) {
    final slot = _slots[pluginId];
    if (slot == null || slot.removed) return;
    final event = PluginFaultEvent(
      pluginId: pluginId,
      fault: redactPluginFault(
        fault,
        (text) => _redactor.redactText(pluginId, text),
      ),
      entryPoint: fault.entryPoint,
      runtimeDiscarded: false,
      workerAbandoned: false,
      hostDetected: true,
    );
    _onFault(slot, event);
    slot.extra?.faulted(event);
  }

  /// Suspends [pluginId] for [reason] (for example by the credit ledger,
  /// design D16). A call it is running is cancelled and fails with
  /// [PluginSuspended], like its queued calls. Completes when the runtime is
  /// suspended and, for a reason that survives restarts, the suspension is
  /// stored. Does nothing for an unknown id; an existing suspension is kept,
  /// or replaced when [reason] survives restarts and it does not.
  Future<void> suspend(String pluginId, SuspensionReason reason) async {
    _checkOpen();
    final slot = _slots[pluginId];
    if (slot == null) return;
    final current = slot.suspension;
    final suspension = PluginSuspension(
      pluginId: pluginId,
      reason: reason,
      since: _wallClock(),
    );
    if (current != null) {
      if (current.reason.survivesRestart || !reason.survivesRestart) {
        await slot.settled;
        return;
      }
      slot.suspension = suspension;
      _publish(PluginSuspensionChange(pluginId, suspension));
    } else {
      _suspend(slot, suspension);
    }
    if (reason.survivesRestart) await store.write(suspension);
    await slot.settled;
  }

  void _suspend(
    _Slot slot,
    PluginSuspension suspension, {
    bool faulting = false,
  }) {
    slot.suspension = suspension;
    _failQueue(slot, PluginSuspended(suspension.reason));
    final running = slot.running;
    if (running != null && !faulting) {
      final error = PluginSuspended(
        suspension.reason,
        delivered: running.isDelivered,
      );
      final callId = running.callId;
      if (callId != null) running.runtime!.cancel(callId, outcome: error);
      running.fail(error);
    }
    slot.settledCompleter = Completer<void>();
    unawaited(_settleRuntime(slot));
    final callback = onSuspended;
    if (callback != null) {
      try {
        callback(suspension);
      } on Object catch (e, st) {
        Zone.current.handleUncaughtError(e, st);
      }
    }
    _publish(PluginSuspensionChange(slot.id, suspension));
  }

  /// Once nothing runs, moves the runtime to match the slot: suspended
  /// while the plugin is suspended.
  Future<void> _settleRuntime(_Slot slot) async {
    if (slot.pumping || slot.running != null || slot.removed) return;
    final rt = slot.runtime;
    if (slot.suspension != null &&
        (rt.state == PluginRuntimeState.unloaded ||
            rt.state == PluginRuntimeState.ready)) {
      await rt.suspend();
    }
    final done = slot.settledCompleter;
    if (slot.suspension != null && done != null && !done.isCompleted) {
      if (rt.state == PluginRuntimeState.suspended ||
          rt.state == PluginRuntimeState.disposed) {
        done.complete();
      }
    }
  }

  /// The user re-enabled [pluginId]: the suspension ends (also in [store]),
  /// the fault window starts empty and the next call loads a fresh runtime.
  /// Returns whether it was suspended.
  Future<bool> resume(String pluginId) async {
    _checkOpen();
    final slot = _slots[pluginId];
    final suspension = slot?.suspension;
    if (slot == null || suspension == null) return false;
    await slot.settled;
    if (!identical(_slots[pluginId], slot) || slot.suspension == null) {
      return false;
    }
    await store.remove(pluginId);
    if (slot.runtime.state == PluginRuntimeState.suspended) {
      slot.runtime.resume();
    }
    slot
      ..suspension = null
      ..settledCompleter = null
      ..faults.clear();
    _publish(PluginSuspensionChange(pluginId, null));
    return true;
  }

  void _publish(PluginSuspensionChange change) {
    if (!_changes.isClosed) _changes.add(change);
  }

  // -------------------------------------------------------------------------
  // Seam for task 2.9 (idle unload, LRU cap of loaded runtimes).

  /// The runtimes that hold a worker (loading, ready or busy).
  List<PluginRuntimeStatus> get loadedRuntimes => [
    for (final slot in _slots.values)
      if (const {
        PluginRuntimeState.loading,
        PluginRuntimeState.ready,
        PluginRuntimeState.busy,
      }.contains(slot.runtime.state))
        _status(slot),
  ];

  /// The status of [pluginId]'s runtime, or null when it is not installed.
  PluginRuntimeStatus? statusOf(String pluginId) {
    final slot = _slots[pluginId];
    return slot == null ? null : _status(slot);
  }

  PluginRuntimeStatus _status(_Slot slot) => PluginRuntimeStatus(
    pluginId: slot.id,
    state: slot.runtime.state,
    lastUsed: slot.lastUsed,
    queuedCalls: slot.queue.length,
    idle: _isIdle(slot),
  );

  bool _isIdle(_Slot slot) =>
      slot.runtime.state == PluginRuntimeState.ready &&
      !slot.pumping &&
      slot.running == null &&
      slot.queue.isEmpty;

  /// Unloads [pluginId]'s runtime if it is idle (ready, no call running or
  /// queued); the next call reloads it. Returns whether it unloaded.
  Future<bool> unloadIfIdle(String pluginId) async {
    final slot = _slots[pluginId];
    if (slot == null || !_isIdle(slot)) return false;
    slot.idleTimer?.cancel();
    final unloading = slot.runtime.unload();
    _notify();
    await unloading;
    return true;
  }

  /// Starts [slot]'s idle countdown when it is idle.
  void _armIdleTimer(_Slot slot) {
    slot.idleTimer?.cancel();
    if (_disposed || slot.removed || !_isIdle(slot)) return;
    final left = pluginIdleUnloadAfter - (clock.now - slot.lastUsed);
    slot.idleTimer = clock.timer(left.isNegative ? Duration.zero : left, () {
      if (_isIdle(slot) && clock.now - slot.lastUsed >= pluginIdleUnloadAfter) {
        unawaited(unloadIfIdle(slot.id));
      }
    });
  }

  int get _loadedCount => [
    for (final slot in _slots.values)
      if (slot.reserved ||
          const {
            PluginRuntimeState.loading,
            PluginRuntimeState.ready,
            PluginRuntimeState.busy,
          }.contains(slot.runtime.state))
        slot,
  ].length;

  /// The idle runtime used least recently, or null.
  _Slot? _lruIdle() {
    _Slot? best;
    for (final slot in _slots.values) {
      if (_isIdle(slot) && (best == null || slot.lastUsed < best.lastUsed)) {
        best = slot;
      }
    }
    return best;
  }

  /// Wakes every plugin waiting for a loaded-runtime slot to look again.
  void _notify() {
    final done = _wake;
    _wake = Completer<void>();
    done.complete();
  }

  /// Waits, in arrival order, until [slot] may load a runtime (reserving
  /// the place), evicting the least recently used idle runtime when the cap
  /// is reached, or making room ([_makeRoom]). Returns false when the plugin
  /// no longer wants one (its queue emptied, it was suspended or removed).
  Future<bool> _acquireLoadSlot(_Slot slot) async {
    bool wanted() =>
        !_disposed &&
        !slot.removed &&
        slot.suspension == null &&
        slot.queue.isNotEmpty;
    _loadWaiters.add(slot);
    final since = clock.now;
    Timer? patience;
    try {
      while (wanted()) {
        final wake = _wake.future;
        if (identical(_loadWaiters.first, slot)) {
          if (_loadedCount < pluginMaxLoadedRuntimes) {
            slot.reserved = true;
            return true;
          }
          final victim = _lruIdle();
          if (victim != null) {
            victim.idleTimer?.cancel();
            await victim.runtime.unload();
            continue;
          }
          final lookAgain = _makeRoom(since);
          patience?.cancel();
          patience = lookAgain == null ? null : clock.timer(lookAgain, _notify);
        }
        await wake;
      }
      return false;
    } finally {
      patience?.cancel();
      _loadWaiters.remove(slot);
      _notify();
    }
  }

  /// Puts out the longest running call that may be, for a plugin waiting
  /// since [since]; see "Making room" in the library documentation. Returns
  /// after what time to look again, or null when [_notify] will tell.
  Duration? _makeRoom(Duration since) {
    _PendingCall? longest;
    for (final slot in _slots.values) {
      final call = slot.running;
      if (call == null) continue;
      if (call.putOut) return null;
      if (call.callId == null || _keepsPlace(slot)) continue;
      if (longest == null || call.startedAt < longest.startedAt) longest = call;
    }
    if (longest == null) return null;
    final from = longest.startedAt > since ? longest.startedAt : since;
    final left = pluginPlacePatience - (clock.now - from);
    if (left > Duration.zero) return left;
    longest.putOut = true;
    longest.runtime!.cancel(
      longest.callId!,
      outcome: const PluginRateLimited(
        RateLimitReason.slotNeeded,
        retryAfterSeconds: pluginQueueRetryAfterSeconds,
      ),
    );
    return null;
  }

  /// Whether [slot]'s plugin has a call that must not lose its place.
  bool _keepsPlace(_Slot slot) {
    final running = slot.running;
    return slot.queue.any((p) => p.keepsPlace) ||
        running != null &&
            (running.keepsPlace || (running.runtime?.askedUser ?? false));
  }

  // -------------------------------------------------------------------------

  PluginRuntime _newRuntime(_Slot slot, PluginBundle bundle) =>
      _factory(bundle, _SlotObserver(this, slot));

  void _failQueue(_Slot slot, PluginRuntimeException error) {
    final waiting = [...slot.queue];
    slot.queue.clear();
    for (final p in waiting) {
      p.queueTimer?.cancel();
      // A spend was made against this very plugin: say what changed.
      final now = generationOf(slot.id);
      p.fail(
        p.generation != null && p.generation != now.number
            ? PluginGenerationChanged(slot.id, now.cause)
            : error,
      );
    }
    _notify();
  }

  void _checkOpen() {
    if (_disposed) throw StateError('the scheduler is disposed');
  }
}

/// One installed plugin.
final class _Slot {
  _Slot(this.id, this.lastUsed);

  final String id;
  late PluginRuntime runtime;
  final queue = Queue<_PendingCall>();
  _PendingCall? running;
  bool pumping = false;

  /// Holds a loaded-runtime slot for a load about to start.
  bool reserved = false;

  /// Disposes the runtime, and the one of the replaced version that a
  /// [PluginScheduler.replace] still lets finish its call.
  Future<void> disposeRuntimes() => Future.wait([
    for (final rt in {runtime, ?running?.runtime}) rt.dispose(),
  ]);

  /// Counts down to the idle unload.
  Timer? idleTimer;
  bool removed = false;

  /// What [PluginScheduler.replace] was asked to do when the running call of
  /// the replaced version ends.
  void Function()? onSwitched;
  Duration lastUsed;
  PluginSuspension? suspension;

  /// Completes when the runtime has reached `suspended` for the current
  /// suspension.
  Completer<void>? settledCompleter;

  /// Counted faults in the window, oldest first.
  final faults = ListQueue<(Duration, PluginFaultEvent)>();

  /// Completes when the current suspension has taken the runtime out of
  /// service (at once when not suspended).
  Future<void> get settled => settledCompleter?.future ?? Future.value();

  /// The plugin's extra observer (`observerFor`).
  PluginCallObserver? extra;
}

/// One call made through [PluginScheduler.call].
final class _PendingCall {
  _PendingCall(
    this.entryPoint,
    this.args, {
    required this.generation,
    required this.changesAccount,
    required this.keepsPlace,
  });

  /// See [PluginScheduler.call].
  final int? generation;
  final bool changesAccount;
  final bool keepsPlace;

  /// When it left the queue (its load counts as running).
  Duration startedAt = Duration.zero;

  /// Cancelled to make room.
  bool putOut = false;

  final String entryPoint;
  final List<Object?> args;
  final _result = Completer<Object?>();
  final _finished = Completer<void>();
  Timer? queueTimer;

  /// The runtime it started on, and its call id once sent.
  PluginRuntime? runtime;
  int? callId;

  Future<Object?> get result => _result.future;

  /// Completes when the scheduler stopped running it (after [result], or
  /// later when it was failed early while running).
  Future<void> get finished => _finished.future;

  bool get isDone => _result.isCompleted;

  /// It was handed to the runtime; false while queued or loading.
  bool get isDelivered => callId != null;

  void succeed(Object? value) {
    if (!_result.isCompleted) _result.complete(value);
  }

  void fail(Object error) {
    if (!_result.isCompleted) _result.completeError(error);
  }

  void markFinished() {
    if (!_finished.isCompleted) _finished.complete();
  }
}

/// The observer of one slot's runtimes: counts faults, forwards everything
/// to the plugin's extra observer.
final class _SlotObserver extends PluginCallObserver {
  _SlotObserver(this._scheduler, this._slot);

  final PluginScheduler _scheduler;
  final _Slot _slot;

  PluginCallObserver? get _extra => _slot.extra;

  @override
  void callStarted(int callId, String entryPoint) =>
      _extra?.callStarted(callId, entryPoint);

  @override
  void hostWaitStarted(int callId, int requestId, String member) =>
      _extra?.hostWaitStarted(callId, requestId, member);

  @override
  void hostWaitEnded(int callId, int requestId) =>
      _extra?.hostWaitEnded(callId, requestId);

  @override
  void userWaitStarted(int callId, int requestId, Duration deadlineRemaining) =>
      _extra?.userWaitStarted(callId, requestId, deadlineRemaining);

  @override
  void userWaitEnded(
    int callId,
    int requestId,
    Duration waited,
    Duration callTotal,
  ) => _extra?.userWaitEnded(callId, requestId, waited, callTotal);

  @override
  void userWaitCapReached(int callId, Duration callTotal) =>
      _extra?.userWaitCapReached(callId, callTotal);

  @override
  void callEnded(int callId) => _extra?.callEnded(callId);

  @override
  void faulted(PluginFaultEvent event) {
    // Counted first, so the plugin's observer sees the suspension state the
    // fault caused.
    _scheduler._onFault(_slot, event);
    _extra?.faulted(event);
  }
}

/// Test seam, hidden from the package's public API like
/// [PluginRuntimeTesting] (`testing.dart` exports it): the device journey of
/// task 2.14 watches a runaway plugin's own worker exit, and wedges one.
extension PluginSchedulerTesting on PluginScheduler {
  /// The runtime of [pluginId], or null when it is not installed.
  PluginRuntime? runtimeForTesting(String pluginId) =>
      _slots[pluginId]?.runtime;
}
