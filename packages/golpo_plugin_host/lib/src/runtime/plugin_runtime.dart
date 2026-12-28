/// The main-isolate side of one plugin's runtime: the lifecycle state
/// machine (plugin-sandbox spec, "Deterministic lifecycle") over a worker
/// isolate (`plugin_worker.dart`), and the main half of the message
/// protocol and promise bridging (`worker_protocol.dart`, design D3).
///
/// Every message from the worker is untrusted input: it is decoded with
/// bounds by [WorkerMessage.fromWire] and then checked against what is in
/// flight here (the call, a granted member, a fresh host request id, the
/// per-call log bound). A violation is a fault of the runtime: the worker is
/// killed, the call fails with `plugin-fault` reason `runtime-error`, and
/// nothing the message asked for happens.
///
/// The watchdog (task 2.7, design D4) lives here too: every load and call
/// runs under a wall-clock [CallDeadline] (`policy.dart`), an expired one
/// cancels with `plugin-fault` reason `timeout`, a worker that does not
/// confirm a cancel within [PluginRuntime.cancelGrace] is abandoned, and a
/// limit fault leaves the runtime unloaded so that [PluginRuntime.run]
/// recreates it for the next call. The CPU budget is the shim's (per call,
/// host waits excluded). While host-owned sheets wait for the user the
/// deadline is frozen (task 2.19, see `_syncUserWait`), for at most
/// [pluginUserWaitCap] per call.
///
/// Seams for later tasks: `PluginScheduler` (2.8, `plugin_scheduler.dart`)
/// queues calls in front of the runtime (one call at a time here: a second
/// call while busy is an [IllegalTransition]), counts the faults reported to
/// [PluginCallObserver.faulted] and decides when to [PluginRuntime.suspend];
/// 2.9 calls [PluginRuntime.unload] for idle and least-recently-used
/// runtimes; host services pause a call's deadline while a host-owned
/// sheet waits for the user through [HostRequest.pauseForUser] (2.19);
/// 2.10/2.11 implement [PluginLogSink]; group 3 implements [HostDispatcher].
/// The granted host members come from the bundle's verified facts through
/// [HostApiSurface.grant] (task 3.2), never from the caller, and a call
/// that fails with a genuine `host.PluginError` of a non-fault code ends
/// with the matching [PluginReportedError] (`normalizePluginFailure`).
///
/// Plugin-supplied text never leaves a runtime unredacted (PLG-421): every
/// [PluginFault] a load or call fails with, reports to
/// [PluginCallObserver.faulted] or records as [PluginRuntime.lastFailure],
/// and every [PluginReportedError] message, has been passed through the
/// plugin's [PluginRuntime.secrets] and the log pattern rules
/// (`SecretRedactor.redactText`) before it was cut to its bound. Redaction
/// runs on the main isolate when the worker's error arrives, so a secret a
/// host service registered while answering the same call (the sign-in
/// callback, a secure-storage read) is already covered: the service
/// registered it before its answer was posted to the worker, and the error
/// can only come after that answer.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:golpo_core/golpo_core.dart';

import '../logging/redaction.dart';
import '../logging/secret_registry.dart';
import '../native/quickjs_bindings.dart';
import '../policy.dart';
import '../services/host_api.dart';
import '../services/plugin_errors.dart';
import '../services/sign_in_callback.dart';
import 'host_bridge.dart';
import 'host_work.dart';
import 'plugin_worker.dart';
import 'runtime_errors.dart';
import 'runtime_state.dart';
import 'watchdog.dart';
import 'worker_protocol.dart';

/// What a runtime loads: the installed plugin's verified facts. The host
/// API members the plugin sees are computed from [apiVersion],
/// [capabilities], [networkDomains] and [secureStorage]
/// ([HostApiSurface.grant]); the defaults grant the least (API 1.0, no
/// network domain, no secure storage).
final class PluginBundle {
  const PluginBundle({
    required this.pluginId,
    required this.capabilities,
    required this.bundlePath,
    required this.sha256,
    this.apiVersion = const ApiVersion(1, 0),
    this.networkDomains = const [],
    this.secureStorage = false,
  });

  /// The facts of a verified, installed [manifest] whose bundle is stored at
  /// [bundlePath].
  factory PluginBundle.fromManifest(
    PluginManifest manifest, {
    required String bundlePath,
  }) => PluginBundle(
    pluginId: manifest.id,
    capabilities: Set.unmodifiable(manifest.capabilities),
    bundlePath: bundlePath,
    sha256: manifest.bundle.sha256,
    apiVersion: manifest.apiVersion,
    networkDomains: manifest.permissions.network,
    secureStorage: manifest.permissions.secureStorage,
  );

  /// The verified manifest id.
  final String pluginId;

  /// The declared capabilities; each one's entry points must exist.
  final Set<PluginCapability> capabilities;

  /// The declared (and negotiated) plugin API version (`apiVersion`).
  final ApiVersion apiVersion;

  /// The declared network domains (`permissions.network`).
  final List<String> networkDomains;

  /// Whether the manifest declares `permissions.secureStorage`.
  final bool secureStorage;

  /// The stored bundle file (`plugins/<id>/<version>/<bundle>`, design D6).
  final String bundlePath;

  /// Lowercase hex SHA-256 recorded at install (the verified manifest's
  /// `bundle.sha256`); the bundle is re-hashed against it on every load.
  final String sha256;
}

/// The default sandbox limits, from `policy.dart`.
const defaultSandboxLimits = SandboxLimits(
  memoryBytes: pluginHeapLimitBytes,
  stackBytes: pluginStackLimitBytes,
  cpuBudget: pluginCpuBudget,
);

/// One plugin's runtime slot. Create one per installed plugin; it starts
/// [PluginRuntimeState.unloaded].
///
/// Operations that are not allowed in the current state fail with
/// [IllegalTransition] (or [PluginRuntimeDisposed] once disposed) and change
/// nothing. Every returned future completes, with a value or a
/// [PluginRuntimeException], also when the worker dies or the runtime is
/// disposed meanwhile.
final class PluginRuntime {
  /// The host members the plugin sees are granted by [hostApi] (the app's
  /// table by default; tests pass another to prove version gating) from
  /// [bundle]'s verified facts: [ArgumentError] when its API version is not
  /// supported. Requests go to [hostDispatcher] (without one every request
  /// is refused). Log entries go to [logSink]; [observer] sees calls, host
  /// waits and faults.
  ///
  /// The watchdog's timing ([callDeadline], [loadDeadline], [cancelGrace],
  /// [abandonedKillDelay]) defaults to `policy.dart` and is measured on
  /// [clock] (the real clock by default; tests inject a fake one).
  ///
  /// [secrets] is the registry whose values of this plugin are hidden in
  /// every error and fault text (see the library comment); without it only
  /// the pattern rules apply.
  ///
  /// [signInFlavour] is the app's flavour, which an account plugin's
  /// `host.auth.callbackUrl` names. It has no default, so that no caller
  /// gives a plugin another flavour's address by leaving it out.
  PluginRuntime(
    this.bundle, {
    this.limits = defaultSandboxLimits,
    this.exitGrace = pluginWorkerExitGrace,
    HostApiSurface hostApi = HostApiSurface.current,
    this.hostDispatcher,
    this.logSink,
    this.observer,
    WatchdogClock? clock,
    this.callDeadline = pluginCallDeadlineFor,
    this.loadDeadline = pluginLoadDeadline,
    this.cancelGrace = pluginCancelGrace,
    this.abandonedKillDelay = pluginAbandonedWorkerKillDelay,
    required this.signInFlavour,
    this.secrets,
  }) : _redactor = SecretRedactor(secrets ?? InMemorySecretRegistry()),
       entryPoints = requiredEntryPoints(bundle.capabilities),
       hostApi = hostApi.grant(
         declared: bundle.apiVersion,
         capabilities: bundle.capabilities,
         networkDomains: bundle.networkDomains,
         secureStorage: bundle.secureStorage,
       ),
       clock = clock ?? SystemWatchdogClock() {
    hostMembers = List.unmodifiable(this.hostApi.asyncMembers);
    hostValues = Map.unmodifiable({
      for (final m in this.hostApi.valueMembers)
        m.name: switch (m.value!) {
          HostValue.signInCallbackUrl => SignInCallbackAddress(
            bundle.pluginId,
            flavour: signInFlavour,
          ).url,
        },
    });
    // Defence in depth: the table is checked by grant; these are the
    // worker's and the shim's own bounds.
    final seen = <String>{};
    for (final m in hostMembers) {
      final head = m.split('.').first;
      if (!isHostMemberName(m) ||
          const {'log', 'apiVersion', 'PluginError'}.contains(head) ||
          !seen.add(m)) {
        throw StateError('$m is not a valid host member');
      }
    }
    for (final m in hostValues.keys) {
      if (!isHostMemberName(m) || !m.contains('.') || !seen.add(m)) {
        throw StateError('$m is not a valid host value');
      }
    }
    if (hostMembers.length + hostValues.length > maxAsyncHostMembers) {
      throw StateError('too many host members');
    }
  }

  final PluginBundle bundle;

  /// The limits each runtime is created with.
  final SandboxLimits limits;

  /// How long a worker asked to exit may take before it is killed.
  final Duration exitGrace;

  /// The entry points every load checks, from the declared capabilities.
  final List<String> entryPoints;

  /// What the plugin was granted: its negotiated API version and every
  /// member of its `host` object.
  final HostApiGrant hostApi;

  /// The async host members installed in every runtime (from [hostApi]).
  late final List<String> hostMembers;

  /// The read-only string members installed in every runtime besides
  /// `apiVersion` (from [hostApi]): `auth.callbackUrl` of an account
  /// plugin.
  late final Map<String, String> hostValues;

  /// The flavour whose callback scheme `host.auth.callbackUrl` uses.
  final SignInFlavour signInFlavour;
  final HostDispatcher? hostDispatcher;
  final PluginLogSink? logSink;
  final PluginCallObserver? observer;

  /// The plugin's secrets, hidden in error and fault texts; null: the
  /// pattern rules only.
  final SecretRegistry? secrets;
  final SecretRedactor _redactor;

  /// This plugin's share of the main isolate, for its host requests and log
  /// entries.
  final _uiShare = UiShare();

  /// The clock deadlines and graces are measured on.
  final WatchdogClock clock;

  /// The wall-clock deadline of a call to an entry point (default: the
  /// table in `policy.dart`).
  final Duration Function(String entryPoint) callDeadline;

  /// The wall-clock deadline of a load.
  final Duration loadDeadline;

  /// How long the worker may take to confirm a cancel before it is
  /// abandoned (design D4's 2 seconds).
  final Duration cancelGrace;

  /// How long an abandoned worker may keep running before it is killed
  /// immediately.
  final Duration abandonedKillDelay;

  PluginRuntimeState _state = PluginRuntimeState.unloaded;
  final _states = StreamController<PluginRuntimeState>.broadcast();
  _WorkerConnection? _worker;
  PluginRuntimeException? _lastFailure;
  _ActiveCall? _active;
  CallDeadline? _loadDeadline;
  int _loadLogs = 0;
  int _nextId = 1;
  int _loads = 0;

  /// Abandoned workers of each plugin id that have not exited yet, kept
  /// per id for the life of the main isolate rather than per runtime
  /// object, so the [pluginMaxAbandonedWorkers] bound also holds when a
  /// runtime is replaced (a plugin update, task 2.8) or recreated.
  static final _abandonedById = <String, Set<_WorkerConnection>>{};

  /// Abandoned workers of this plugin id that have not exited yet.
  Set<_WorkerConnection> get _abandoned =>
      _abandonedById[bundle.pluginId] ?? const {};

  /// Test seam ([PluginRuntimeTesting]): how the next worker stalls.
  WorkerStall? _nextStall;

  /// The current state.
  PluginRuntimeState get state => _state;

  /// Every state change, in order (for the management UI); [state] is
  /// always current, events arrive asynchronously. Closes after [PluginRuntimeState.disposed].
  Stream<PluginRuntimeState> get states => _states.stream;

  /// Why the last load failed or the runtime was lost ([PluginFault] or
  /// [PluginDamaged]); cleared by a successful load. A [PluginDamaged] here
  /// marks the plugin `damaged` and offers reinstall.
  PluginRuntimeException? get lastFailure => _lastFailure;

  /// The current worker isolate, if one is running (tests use it to observe
  /// that the isolate exits).
  Isolate? get workerIsolate => _worker?.isolate;

  /// The id of the call in flight (set synchronously by [call]), or null.
  int? get activeCallId => _active?.id;

  /// Host requests of the call in flight that are waiting for a service.
  int get pendingHostRequests => _active?.ops.length ?? 0;

  /// Whether the call in flight has opened a host-owned sheet for the user
  /// ([HostRequest.pauseForUser]), still open or not.
  bool get askedUser => _active?.askedUser ?? false;

  /// How many loads succeeded so far: each one is a fresh QuickJS runtime
  /// (with the bundle re-hashed and re-evaluated), so a change shows that
  /// the runtime was recreated.
  int get loadCount => _loads;

  /// The wall-clock deadline of call [callId] while it is in flight, else
  /// null. Read only: it is paused only through [HostRequest.pauseForUser].
  DeadlineStatus? deadlineOf(int callId) {
    final call = _active;
    return call != null && call.id == callId ? call.deadline : null;
  }

  /// The deadline of the load in progress, if any.
  CallDeadline? get loadDeadlineInProgress => _loadDeadline;

  /// Abandoned workers of this plugin id still running (stuck in native code
  /// or wedged), from this runtime object or an earlier one with the same
  /// id; see [AbandonedWorkers] for the process-wide counts.
  int get abandonedWorkersRunning => _abandoned.length;

  void _moveTo(PluginRuntimeState to) {
    if (!_state.canMoveTo(to)) {
      // Every internal transition is in the table; reaching this is a host
      // bug, never a plugin's doing.
      throw StateError('illegal internal transition $_state -> $to');
    }
    _state = to;
    _states.add(to);
    if (to == PluginRuntimeState.disposed) unawaited(_states.close());
  }

  void _require(Set<PluginRuntimeState> from, String operation) {
    if (_state == PluginRuntimeState.disposed) {
      throw const PluginRuntimeDisposed();
    }
    if (!from.contains(_state)) throw IllegalTransition(_state, operation);
  }

  /// Drops the current worker after it lost its runtime and moves to
  /// unloaded, recording [failure].
  void _lose(_WorkerConnection conn, PluginRuntimeException failure) {
    _lastFailure = _redacted(failure);
    _worker = null;
    unawaited(conn.close());
    _moveTo(PluginRuntimeState.unloaded);
  }

  /// unloaded -> loading -> ready. On failure the state returns to
  /// unloaded, [lastFailure] records the error and the same error is thrown:
  /// [PluginDamaged] (hash mismatch, unreadable bundle: nothing evaluated)
  /// or [PluginFault] (evaluation fault, missing entry point, worker died).
  /// [PluginRuntimeDisposed] when disposed before or during the load.
  ///
  /// The load runs under [loadDeadline]: when it passes, running top-level
  /// code is interrupted and the load fails with `plugin-fault` reason
  /// `timeout` (the worker is abandoned if it does not stop within
  /// [cancelGrace]). Refused with `runtime-error`, before anything starts,
  /// while [pluginMaxAbandonedWorkers] abandoned workers of this plugin are
  /// still running.
  Future<void> load() async {
    _require(const {PluginRuntimeState.unloaded}, 'load');
    if (_abandoned.length >= pluginMaxAbandonedWorkers) {
      final refused = PluginFault(
        PluginFaultReason.runtimeError,
        message:
            '${_abandoned.length} abandoned workers of this plugin are still '
            'running',
      );
      _lastFailure = refused;
      throw refused;
    }
    _moveTo(PluginRuntimeState.loading);
    _loadLogs = 0;
    final conn = _WorkerConnection(
      exitGrace,
      _onWorkerLost,
      _onWorkerEvent,
      stall: _nextStall,
    );
    _nextStall = null;
    _worker = conn;
    PluginFault? timedOut;
    Timer? grace;
    final deadline = CallDeadline(loadDeadline, clock, () {
      if (!identical(_worker, conn) || _state != PluginRuntimeState.loading) {
        return;
      }
      timedOut = PluginFault(
        PluginFaultReason.timeout,
        message: 'the load did not finish within its $loadDeadline deadline',
      );
      golpo_qjs_flag_store(conn.cancelFlag, 1);
      grace = clock.timer(cancelGrace, () {
        if (!identical(_worker, conn)) return;
        _worker = null;
        _lastFailure = timedOut;
        _moveTo(PluginRuntimeState.unloaded);
        _abandon(conn, timedOut!);
      });
    });
    _loadDeadline = deadline;
    try {
      await _loadWith(conn, () => timedOut);
      _loads++;
    } on PluginRuntimeException catch (e) {
      final failure = _redacted(timedOut ?? e);
      if (identical(_worker, conn)) _lose(conn, failure);
      // Otherwise disposed, abandoned, or the worker died: already torn
      // down there.
      if (_state == PluginRuntimeState.disposed) {
        throw const PluginRuntimeDisposed();
      }
      if (failure is PluginFault) {
        _reportFault(
          PluginFaultEvent(
            pluginId: bundle.pluginId,
            fault: failure,
            runtimeDiscarded: true,
            workerAbandoned: conn.abandoned,
          ),
        );
      }
      throw failure;
    } finally {
      deadline.stop();
      grace?.cancel();
      if (identical(_loadDeadline, deadline)) _loadDeadline = null;
    }
  }

  /// The load proper on [conn]; throws a [PluginRuntimeException] on any
  /// failure (also when [timedOut] reports that the deadline passed, even if
  /// the worker finished meanwhile).
  Future<void> _loadWith(
    _WorkerConnection conn,
    PluginFault? Function() timedOut,
  ) async {
    await conn.start(bundle.pluginId);
    final reply = await conn.request(
      LoadRequest(
        _nextId++,
        bundlePath: bundle.bundlePath,
        expectedSha256: bundle.sha256,
        entryPoints: entryPoints,
        hostMembers: hostMembers,
        hostValues: hostValues,
        apiVersion: '${hostApi.apiVersion}',
        limits: limits,
        cancelFlagAddress: conn.cancelFlag.address,
      ),
    );
    if (!identical(_worker, conn)) throw const PluginRuntimeDisposed();
    if (reply is ErrorReply) throw reply.error;
    if (reply is! ResultReply) {
      throw PluginFault(
        PluginFaultReason.runtimeError,
        message: 'unexpected ${reply.type} reply to load',
      );
    }
    // The deadline passed while the reply travelled: the cancel flag is
    // set, so this runtime is not used.
    final late = timedOut();
    if (late != null) throw late;
    _lastFailure = null;
    _moveTo(PluginRuntimeState.ready);
  }

  /// Calls [entryPoint] like [call], loading the runtime first when it is
  /// unloaded: never loaded, unloaded when idle (task 2.9), or freed by a
  /// limit fault, so the call after a fault gets a fresh runtime with the
  /// bundle re-hashed and re-evaluated (spec: "the next call starts a fresh
  /// runtime"; recreation is lazy). A failed load fails the call with the
  /// load's error. Refused like [call] in other states.
  Future<Object?> run(
    String entryPoint, [
    List<Object?> args = const [],
  ]) async {
    if (!entryPoints.contains(entryPoint)) {
      throw ArgumentError.value(entryPoint, 'entryPoint', 'not declared');
    }
    jsonEncode(args);
    if (_state == PluginRuntimeState.unloaded) await load();
    return call(entryPoint, args);
  }

  /// Calls [entryPoint] with the JSON-encodable [args]: ready -> busy ->
  /// ready, or busy -> unloaded when the call faulted in a way that freed
  /// the runtime (CPU, memory, stack, an interrupted cancel) or the worker
  /// died or broke the protocol. Returns the decoded JSON result.
  ///
  /// An entry point returning a promise keeps the call open until it
  /// settles; meanwhile host requests are dispatched to [hostDispatcher]
  /// and answered. Fails with a [PluginReportedError] when the plugin threw
  /// (or rejected with) a `host.PluginError` of code `auth-required`,
  /// `not-entitled`, `rate-limited` or `network`; otherwise with
  /// [PluginFault] (reason `exception` for any other throw or rejection,
  /// with [PluginFault.thrown]; `output-limit` /
  /// `invalid-output` for a refused result; `timeout` for a promise that can
  /// never settle or when the wall-clock deadline for [entryPoint] passes,
  /// host waits included; limit reasons), [PluginCallCancelled] (or the outcome
  /// given to [cancel]), or [PluginRuntimeDisposed]. [entryPoint] must be
  /// one of [entryPoints] ([ArgumentError] otherwise; capability gating
  /// proper is the gateway's), and [args] must be JSON-encodable
  /// ([JsonUnsupportedObjectError]); both are checked before anything
  /// changes.
  Future<Object?> call(
    String entryPoint, [
    List<Object?> args = const [],
  ]) async {
    if (!entryPoints.contains(entryPoint)) {
      throw ArgumentError.value(entryPoint, 'entryPoint', 'not declared');
    }
    _require(const {PluginRuntimeState.ready}, 'call');
    final argsJson = jsonEncode(args);
    final conn = _worker!;
    final call = _ActiveCall(_nextId++, entryPoint);
    _active = call;
    _moveTo(PluginRuntimeState.busy);
    final limit = callDeadline(entryPoint);
    call.deadline = CallDeadline(limit, clock, () {
      cancel(
        call.id,
        outcome: PluginFault(
          PluginFaultReason.timeout,
          entryPoint: entryPoint,
          message: 'the call did not finish within its $limit deadline',
        ),
      );
    });
    _notify((o) => o.callStarted(call.id, entryPoint));
    try {
      final value = await _complete(conn, call, argsJson);
      await _logged();
      return value;
    } on PluginFault catch (failure, stack) {
      // The error taxonomy: a deliberate host.PluginError with a non-fault
      // code is not a fault (not reported, never counted). Every text of the
      // outcome is redacted, before it is cut.
      final discarded = !identical(_worker, conn);
      await _logged();
      final outcome = normalizePluginFailure(failure, redact: _redactText);
      if (outcome is! PluginFault) throw outcome;
      final fault = outcome;
      if (_state != PluginRuntimeState.disposed) {
        _reportFault(
          PluginFaultEvent(
            pluginId: bundle.pluginId,
            callId: call.id,
            entryPoint: entryPoint,
            fault: fault,
            runtimeDiscarded: discarded,
            workerAbandoned: call.abandoned,
          ),
        );
      }
      Error.throwWithStackTrace(fault, stack);
    }
  }

  /// Waits until the call's log entries have reached the sink, so a plugin
  /// that logs too much waits for its own entries before its next call.
  Future<void> _logged() async {
    if (!_uiShare.isIdle) await _uiShare.idle;
  }

  /// [text] (plugin-supplied, or host text quoting it) with this plugin's
  /// secrets and the pattern rules hidden. Never throws.
  String _redactText(String text) =>
      _redactor.redactText(bundle.pluginId, text);

  /// [failure] with its texts redacted when it is a [PluginFault]; other
  /// failures carry no plugin text.
  PluginRuntimeException _redacted(PluginRuntimeException failure) =>
      failure is PluginFault
      ? redactPluginFault(failure, _redactText)
      : failure;

  /// Sends [call] to [conn] and turns the reply into its outcome.
  Future<Object?> _complete(
    _WorkerConnection conn,
    _ActiveCall call,
    String argsJson,
  ) async {
    final entryPoint = call.entryPoint;
    WorkerMessage? reply;
    PluginRuntimeException? failure;
    try {
      reply = await conn.request(
        CallRequest(call.id, entryPoint: entryPoint, argsJson: argsJson),
      );
    } on PluginRuntimeException catch (e) {
      failure = e;
    } finally {
      _endCall(call);
    }
    final cancelled = call.cancelOutcome;
    if (failure != null || reply == null) {
      if (_state == PluginRuntimeState.disposed) {
        throw const PluginRuntimeDisposed();
      }
      throw cancelled ?? failure ?? const PluginRuntimeDisposed();
    }
    if (!identical(_worker, conn)) throw const PluginRuntimeDisposed();
    switch (reply) {
      case ResultReply(:final json):
        Object? value;
        try {
          value = switch (json) {
            null => null,
            _ when json.length <= hostInlineWorkChars => jsonDecode(json),
            _ => await _decodeLargeResult(bundle.pluginId, json),
          };
        } on FormatException {
          final error = PluginFault(
            PluginFaultReason.runtimeError,
            entryPoint: entryPoint,
            message: 'protocol violation: the result is not JSON',
          );
          if (!identical(_worker, conn)) throw const PluginRuntimeDisposed();
          _lose(conn, error);
          conn.kill();
          throw cancelled ?? error;
        }
        // Disposed or lost while a large result was decoded.
        if (!identical(_worker, conn)) {
          throw cancelled ?? const PluginRuntimeDisposed();
        }
        _moveTo(PluginRuntimeState.ready);
        if (cancelled != null) {
          // The result raced the cancel: discarded (spec: a late result is
          // never delivered).
          conn.rearm();
          throw cancelled;
        }
        return value;
      case ErrorReply(:final error, fatal: true):
        _lose(conn, cancelled ?? error);
        throw cancelled ?? error;
      case ErrorReply(:final error):
        _moveTo(PluginRuntimeState.ready);
        if (cancelled != null) conn.rearm();
        throw cancelled ?? error;
      default:
        final error = PluginFault(
          PluginFaultReason.runtimeError,
          entryPoint: entryPoint,
          message: 'unexpected ${reply.type} reply to call',
        );
        _lose(conn, error);
        throw cancelled ?? error;
    }
  }

  /// Cancels call [callId] if it is in flight (plugin-sandbox spec,
  /// "Cancellation"); returns whether it was. Its pending host requests are
  /// aborted at once (their [HostRequest.cancellation] fires and late
  /// results are discarded), running plugin code is interrupted through the
  /// cancel flag (the runtime is then freed and recreated on the next load,
  /// design D4), and a call waiting for the host is dropped by the worker
  /// without running more plugin code (the runtime stays). The call's
  /// future then fails with [outcome] (the watchdog passes `plugin-fault`
  /// reason `timeout`), never with a result. It completes once the worker
  /// confirmed, or after [cancelGrace] without a confirmation: then the
  /// worker is abandoned (killed before its next event, immediately after
  /// [abandonedKillDelay]), the runtime is unloaded and the next [run]
  /// starts a fresh worker.
  bool cancel(
    int callId, {
    PluginRuntimeException outcome = const PluginCallCancelled(),
  }) {
    final call = _active;
    final conn = _worker;
    if (call == null ||
        conn == null ||
        call.id != callId ||
        call.cancelOutcome != null) {
      return false;
    }
    call.cancelOutcome = outcome;
    golpo_qjs_flag_store(conn.cancelFlag, 1);
    _abortHostRequests(call);
    conn.send(CancelRequest(callId));
    call.grace = clock.timer(cancelGrace, () {
      if (!identical(_active, call) || !identical(_worker, conn)) return;
      // The worker did not confirm: stop waiting for it.
      call.abandoned = true;
      _worker = null;
      _lastFailure = outcome;
      _moveTo(PluginRuntimeState.unloaded);
      _abandon(conn, outcome);
    });
    return true;
  }

  /// Gives up on [conn]: it is killed, its pending requests fail with
  /// [error] at once, and it is tracked until its isolate exits.
  void _abandon(_WorkerConnection conn, PluginRuntimeException error) {
    final id = bundle.pluginId;
    (_abandonedById[id] ??= {}).add(conn);
    unawaited(
      conn.abandon(error, clock, abandonedKillDelay).whenComplete(() {
        final set = _abandonedById[id];
        if (set != null && set.remove(conn) && set.isEmpty) {
          _abandonedById.remove(id);
        }
      }),
    );
  }

  void _reportFault(PluginFaultEvent event) => _notify((o) => o.faulted(event));

  /// ready -> unloaded: disposes of the runtime and its worker (idle unload
  /// and LRU, task 2.9). Completes when the worker has exited, with whether
  /// it confirmed that its native runtime was freed.
  Future<bool> unload() async {
    _require(const {PluginRuntimeState.ready}, 'unload');
    final conn = _worker!;
    _worker = null;
    _moveTo(PluginRuntimeState.unloaded);
    return conn.close();
  }

  /// unloaded or ready -> suspended: stops routing calls and frees the
  /// runtime (task 2.8 decides when; it suspends after the faulting call
  /// ended, so loading and busy are refused). Completes when the worker, if
  /// any, has exited.
  Future<void> suspend() async {
    _require(const {
      PluginRuntimeState.unloaded,
      PluginRuntimeState.ready,
    }, 'suspend');
    final conn = _worker;
    _worker = null;
    _moveTo(PluginRuntimeState.suspended);
    await conn?.close();
  }

  /// suspended -> unloaded: the user re-enabled the plugin; the next load
  /// starts a fresh runtime. Throws [IllegalTransition] from other states.
  void resume() {
    _require(const {PluginRuntimeState.suspended}, 'resume');
    _moveTo(PluginRuntimeState.unloaded);
  }

  /// Any state -> disposed, idempotently: a pending load or call completes
  /// with [PluginRuntimeDisposed], its host requests are aborted, running
  /// plugin code is interrupted through the cancel flag, and the worker
  /// frees its runtime and exits. Completes when the worker (if any) has
  /// exited, with whether it confirmed that its native runtime was freed
  /// (true when there was none).
  Future<bool> dispose() {
    final conn = _worker;
    _worker = null;
    final call = _active;
    if (call != null) _abortHostRequests(call);
    if (_state != PluginRuntimeState.disposed) {
      _moveTo(PluginRuntimeState.disposed);
    }
    return conn?.close() ?? Future.value(true);
  }

  /// The worker died without being asked to (uncaught error, isolate exit,
  /// protocol violation).
  void _onWorkerLost(_WorkerConnection conn, String why) {
    if (!identical(_worker, conn)) return;
    final call = _active;
    if (call != null) _abortHostRequests(call);
    // A pending load or call fails through the connection; only the state
    // moves here.
    _lose(conn, PluginFault(PluginFaultReason.runtimeError, message: why));
  }

  // ---------------------------------------------------------------------
  // Calls and host requests.

  void _notify(void Function(PluginCallObserver) event) {
    final o = observer;
    if (o == null) return;
    try {
      event(o);
    } on Object catch (e, st) {
      Zone.current.handleUncaughtError(e, st);
    }
  }

  /// The call ended (any outcome): nothing of it may keep running.
  void _endCall(_ActiveCall call) {
    call.deadline?.stop();
    call.grace?.cancel();
    _abortHostRequests(call);
    call.userWaitCap?.cancel();
    call.userWaitCap = null;
    if (identical(_active, call)) _active = null;
    _notify((o) => o.callEnded(call.id));
  }

  void _abortHostRequests(_ActiveCall call) {
    if (call.ops.isEmpty) return;
    final ops = [...call.ops.values];
    call.ops.clear();
    for (final op in ops) {
      _endUserWaits(call, op);
    }
    _syncUserWait(call);
    for (final op in ops) {
      op.cancellation.cancel();
      _notify((o) => o.hostWaitEnded(call.id, op.id));
    }
  }

  // ---------------------------------------------------------------------
  // Waiting for the user (task 2.19; design D7 "Time").
  //
  // A host service pauses the deadline of the call it serves through
  // [HostRequest.pauseForUser]. Each pause is a token on its [_HostOp]; the
  // call is "waiting for the user" while any op in flight holds one. Rules:
  //
  // - The deadline is frozen only while the call waits for the user and
  //   every op in flight is paused: another host request in flight (also
  //   one the worker computes itself) means
  //   the plugin is still working, and that time counts. Plugin code runs
  //   only when a call starts or a host request settles (the sandbox has no
  //   timers), so code that runs while the deadline is frozen is bounded by
  //   the call's CPU budget, which pauses never touch.
  // - Waiting time is counted per call (overlapping waits once) and capped
  //   at [pluginUserWaitCap]: then the call is cancelled with
  //   [PluginCallCancelled], which aborts its host requests (every sheet's
  //   cancellation fires, so the sheets close) and is not a plugin fault.
  // - A pause ends with its op: answered, failed or aborted (cancel,
  //   timeout, dispose, worker lost), so none outlives its request.

  /// Starts a pause for [op] of [call]; returns how to end it, or null when
  /// [op] is no longer in flight.
  void Function()? _startUserWait(_ActiveCall call, _HostOp op) {
    if (!identical(_active, call) ||
        !identical(call.ops[op.id], op) ||
        call.cancelOutcome != null) {
      return null;
    }
    final token = Object();
    call.askedUser = true;
    if (op.waits.isEmpty) {
      op.waitingSince = clock.now;
      final left = call.deadline?.remaining ?? Duration.zero;
      _notify((o) => o.userWaitStarted(call.id, op.id, left));
    }
    op.waits.add(token);
    _syncUserWait(call);
    return () {
      if (!op.waits.remove(token) || op.waits.isNotEmpty) return;
      _userWaitEnded(call, op);
      _syncUserWait(call);
    };
  }

  /// Ends every pause of [op] (it left [call]'s ops); the caller syncs.
  void _endUserWaits(_ActiveCall call, _HostOp op) {
    if (op.waits.isEmpty) return;
    op.waits.clear();
    _userWaitEnded(call, op);
  }

  void _userWaitEnded(_ActiveCall call, _HostOp op) {
    final since = op.waitingSince;
    op.waitingSince = null;
    if (since == null) return;
    final waited = clock.now - since;
    final total = _userWaitTotal(call);
    _notify((o) => o.userWaitEnded(call.id, op.id, waited, total));
  }

  /// [call]'s waiting time so far, overlapping waits counted once.
  Duration _userWaitTotal(_ActiveCall call) {
    final since = call.userWaitSince;
    return since == null
        ? call.userWaited
        : call.userWaited + (clock.now - since);
  }

  /// Brings [call]'s deadline and cap timer in line with its pauses.
  void _syncUserWait(_ActiveCall call) {
    final waiting = call.ops.values.any((op) => op.waits.isNotEmpty);
    final since = call.userWaitSince;
    if (waiting && since == null) {
      call.userWaitSince = clock.now;
      final left = pluginUserWaitCap - call.userWaited;
      call.userWaitCap = clock.timer(
        left.isNegative ? Duration.zero : left,
        () => _userWaitCapReached(call),
      );
    } else if (!waiting && since != null) {
      call.userWaited += clock.now - since;
      call.userWaitSince = null;
      call.userWaitCap?.cancel();
      call.userWaitCap = null;
    }
    final deadline = call.deadline;
    if (deadline == null) return;
    if (waiting &&
        !call.working &&
        call.ops.values.every((op) => op.waits.isNotEmpty)) {
      deadline.pause();
    } else {
      deadline.resume();
    }
  }

  void _userWaitCapReached(_ActiveCall call) {
    call.userWaitCap = null;
    if (!identical(_active, call) || call.cancelOutcome != null) return;
    final total = _userWaitTotal(call);
    _notify((o) => o.userWaitCapReached(call.id, total));
    cancel(call.id);
  }

  /// A `host` or `log` message from [conn]'s worker. Throws
  /// [FormatException] for a protocol violation.
  void _onWorkerEvent(_WorkerConnection conn, WorkerMessage msg) {
    if (!identical(_worker, conn)) return;
    switch (msg) {
      case HostRequestMessage():
        _onHostRequest(conn, msg);
      case LogMessage():
        _onLog(msg);
      case WorkingMessage():
        final call = _active;
        if (call == null || msg.id != call.id) {
          throw const FormatException('working for a call not in flight');
        }
        call.working = msg.busy;
        _syncUserWait(call);
      default:
        throw FormatException('unexpected ${msg.type} message');
    }
  }

  void _onHostRequest(_WorkerConnection conn, HostRequestMessage m) {
    final call = _active;
    if (call == null || m.callId != call.id) {
      throw const FormatException('host request for a call not in flight');
    }
    if (m.id <= conn.lastHostRequestId) {
      throw const FormatException('host request id reused');
    }
    conn.lastHostRequestId = m.id;
    if (!hostMembers.contains(m.member)) {
      throw const FormatException('host member not granted');
    }
    if (call.ops.length >= maxHostCallsInFlight) {
      throw const FormatException('too many host requests in flight');
    }
    // Cancelled: the worker drops the request when it sees the cancel.
    if (call.cancelOutcome != null) return;
    final op = _HostOp(m.id);
    call.ops[m.id] = op;
    // An unpaused request in flight: the deadline runs.
    _syncUserWait(call);
    _notify((o) => o.hostWaitStarted(call.id, m.id, m.member));
    _uiShare.run(() => _serve(conn, call, op, m));
  }

  /// Decodes the arguments of host request [op] and dispatches it, in turn.
  /// Large arguments are decoded in another isolate; the turn waits for
  /// them, so requests reach the services in the order they were made.
  FutureOr<void> _serve(
    _WorkerConnection conn,
    _ActiveCall call,
    _HostOp op,
    HostRequestMessage m,
  ) {
    if (!identical(call.ops[op.id], op)) return null; // aborted meanwhile
    if (m.argsJson.length > hostInlineWorkChars) {
      return _serveLarge(conn, call, op, m);
    }
    try {
      _dispatch(conn, call, op, m, decodeHostArguments(m.member, m.argsJson));
    } on FormatException catch (e) {
      conn.violated(e);
    }
  }

  Future<void> _serveLarge(
    _WorkerConnection conn,
    _ActiveCall call,
    _HostOp op,
    HostRequestMessage m,
  ) async {
    final List<Object?> args;
    try {
      args = await _decodeLargeArguments(
        bundle.pluginId,
        m.member,
        m.argsJson,
        op.cancellation,
      );
    } on FormatException catch (e) {
      conn.violated(e);
      return;
    } on Object catch (e) {
      _answer(conn, call, op, _hostError(call, op, e));
      return;
    }
    if (!identical(call.ops[op.id], op)) return;
    _dispatch(conn, call, op, m, args);
  }

  void _dispatch(
    _WorkerConnection conn,
    _ActiveCall call,
    _HostOp op,
    HostRequestMessage m,
    List<Object?> args,
  ) {
    final request = HostRequest(
      pluginId: bundle.pluginId,
      callId: call.id,
      entryPoint: call.entryPoint,
      requestId: m.id,
      member: m.member,
      args: List.unmodifiable(args),
      cancellation: op.cancellation,
      startUserWait: () => _startUserWait(call, op),
    );
    final dispatcher = hostDispatcher;
    final Future<Object?> outcome = dispatcher == null
        ? Future.error(
            const HostCallError(
              'plugin-fault',
              'host services are not available',
              reason: 'host-error',
            ),
          )
        : Future.sync(() => dispatcher.dispatch(request));
    unawaited(
      outcome.then(
        (value) => _answer(conn, call, op, _hostResult(call, op, value)),
        onError: (Object e) => _answer(conn, call, op, _hostError(call, op, e)),
      ),
    );
  }

  /// Delivers the answer to host request [op], unless it was aborted (call
  /// cancelled or ended, runtime gone): then it is discarded.
  void _answer(
    _WorkerConnection conn,
    _ActiveCall call,
    _HostOp op,
    WorkerMessage answer,
  ) {
    if (!identical(call.ops[op.id], op)) return;
    call.ops.remove(op.id);
    _endUserWaits(call, op);
    _syncUserWait(call);
    _notify((o) => o.hostWaitEnded(call.id, op.id));
    if (!identical(_active, call) ||
        !identical(_worker, conn) ||
        call.cancelOutcome != null) {
      return;
    }
    conn.send(answer);
  }

  WorkerMessage _hostResult(_ActiveCall call, _HostOp op, Object? value) {
    final String json;
    try {
      json = value is EncodedHostResult ? value.json : jsonEncode([value]);
    } on Object {
      return HostErrorMessage(
        op.id,
        callId: call.id,
        code: 'plugin-fault',
        reason: PluginFaultReason.invalidOutput.wireName,
        message: 'the host service returned a value that is not JSON',
      );
    }
    // A cheap pre-check (UTF-16 units never exceed UTF-8 bytes); the
    // shim's reader enforces the exact byte, depth and item limits.
    if (json.length > maxPluginValueBytes + 2) {
      return HostErrorMessage(
        op.id,
        callId: call.id,
        code: 'plugin-fault',
        reason: PluginFaultReason.outputLimit.wireName,
        message: 'the host result exceeds the output limit',
      );
    }
    return HostResultMessage(op.id, callId: call.id, json: json);
  }

  WorkerMessage _hostError(_ActiveCall call, _HostOp op, Object error) {
    if (error is HostCallError) {
      return HostErrorMessage(
        op.id,
        callId: call.id,
        code: _bounded(error.code, maxPluginErrorCodeChars),
        message: _bounded(error.message, maxHostErrorMessageChars),
        reason: error.reason == null
            ? null
            : _bounded(error.reason!, maxPluginErrorCodeChars),
        retryAfterSeconds: error.retryAfterSeconds,
      );
    }
    // Never leak host internals into plugin code.
    return HostErrorMessage(
      op.id,
      callId: call.id,
      code: 'plugin-fault',
      reason: 'host-error',
      message: 'the host service failed',
    );
  }

  void _onLog(LogMessage m) {
    final call = _active;
    final String? entryPoint;
    if (m.id == 0) {
      if (_state != PluginRuntimeState.loading) {
        throw const FormatException('load log entry outside a load');
      }
      if (++_loadLogs > maxLogEntriesPerCall + 1) {
        throw const FormatException('too many log entries');
      }
      entryPoint = null;
    } else {
      if (call == null || call.id != m.id) {
        throw const FormatException('log entry for a call not in flight');
      }
      if (++call.logs > maxLogEntriesPerCall + 1) {
        throw const FormatException('too many log entries');
      }
      entryPoint = call.entryPoint;
    }
    Map<String, Object?>? fields;
    final fieldsJson = m.fieldsJson;
    if (fieldsJson != null) {
      final Object? decoded;
      try {
        decoded = jsonDecode(fieldsJson);
      } on FormatException {
        throw const FormatException('log fields are not JSON');
      }
      if (decoded is! Map<String, Object?>) {
        throw const FormatException('log fields are not an object');
      }
      fields = Map.unmodifiable(decoded);
    }
    final sink = logSink;
    if (sink == null) return;
    final entry = m.dropped > 0
        ? PluginLogEntry(
            pluginId: bundle.pluginId,
            time: DateTime.now(),
            level: PluginLogLevel.warn,
            message:
                '${m.dropped} log entries were dropped (at most '
                '$maxLogEntriesPerCall per call)',
            callId: m.id == 0 ? null : m.id,
            entryPoint: entryPoint,
            fromHost: true,
          )
        : PluginLogEntry(
            pluginId: bundle.pluginId,
            time: DateTime.now(),
            level: m.level,
            message: m.message,
            fields: fields,
            callId: m.id == 0 ? null : m.id,
            entryPoint: entryPoint,
          );
    // Redacting an entry takes time, and a call may write many at once.
    _uiShare.run(() {
      try {
        sink.add(entry);
      } on Object catch (e, st) {
        Zone.current.handleUncaughtError(e, st);
      }
    });
  }
}

// Top-level: the closures sent to the isolate capture only their text.
Future<List<Object?>> _decodeLargeArguments(
  String pluginId,
  String member,
  String json,
  HostCallCancellation cancellation,
) => runOffUi(
  pluginId,
  _argumentDecoder(member, json),
  cancellation: cancellation,
);

Future<Object?> _decodeLargeResult(String pluginId, String json) =>
    runOffUi(pluginId, _resultDecoder(json));

List<Object?> Function() _argumentDecoder(String member, String json) =>
    () => decodeHostArguments(member, json, prepare: true);

Object? Function() _resultDecoder(String json) =>
    () => jsonDecode(json);

String _bounded(String s, int max) => s.length <= max ? s : s.substring(0, max);

/// The call in flight.
final class _ActiveCall {
  _ActiveCall(this.id, this.entryPoint);

  final int id;
  final String entryPoint;

  /// Host requests dispatched and not yet answered or aborted.
  final ops = <int, _HostOp>{};
  int logs = 0;

  /// Whether the worker is computing host calls itself ([WorkingMessage]).
  bool working = false;

  /// Set by [PluginRuntime.cancel]: the outcome the call ends with.
  PluginRuntimeException? cancelOutcome;

  /// The wall-clock deadline (set as the call starts).
  CallDeadline? deadline;

  /// Runs from the cancel until the worker confirms; abandons it on expiry.
  Timer? grace;

  /// Whether the worker was abandoned during this call.
  bool abandoned = false;

  /// Whether a host-owned sheet was opened for the user during this call.
  bool askedUser = false;

  /// Time waited for the user in earlier stretches (task 2.19).
  Duration userWaited = Duration.zero;

  /// When the current stretch of waiting for the user began, or null.
  Duration? userWaitSince;

  /// Fires at [pluginUserWaitCap] of waiting, while waiting.
  Timer? userWaitCap;
}

/// Process-wide (per main isolate) counts of abandoned plugin workers, for
/// diagnostics and tests. An abandoned worker is killed "before its next
/// event": a worker stuck in native code finishes the event it is in when
/// that returns, and since the cancel flag is set, that event ends by
/// interrupting the plugin and freeing its runtime on the worker's own
/// thread (the only thread that may free it). Only a worker still running
/// after [PluginRuntime.abandonedKillDelay] is killed where it is; its
/// runtime is then reclaimed by the garbage collector's finalizer, never
/// freed from the main isolate (native memory another thread may still be
/// executing in is never freed). [unconfirmed] counts those.
abstract final class AbandonedWorkers {
  static int _total = 0;
  static int _running = 0;
  static int _unconfirmed = 0;

  /// Workers abandoned so far.
  static int get total => _total;

  /// Abandoned workers whose isolate has not exited yet (each holds a
  /// thread and, until it returns, its runtime's memory).
  static int get running => _running;

  /// Abandoned workers that exited without confirming that their runtime
  /// was freed: each runtime (at most the heap limit) waits for the
  /// garbage collector's finalizer.
  static int get unconfirmed => _unconfirmed;
}

/// One dispatched host request.
final class _HostOp {
  _HostOp(this.id);

  final int id;
  final cancellation = HostCallCancellation();

  /// Active pauses from [HostRequest.pauseForUser] (task 2.19).
  final waits = <Object>{};

  /// When [waits] became non-empty, or null.
  Duration? waitingSince;
}

/// One worker isolate and its ports. Owns the native cancel flag, which is
/// freed only after the isolate has exited (no code that could read it
/// runs any more): the worker's sandbox may hold its address until then.
///
/// Worker messages arrive on [_inbox]; the isolate's exit and error
/// notifications on a separate [_control] port the worker never learns
/// about, so a (compromised) worker cannot fake its own exit and get the
/// cancel flag freed while it still runs.
final class _WorkerConnection {
  _WorkerConnection(this._exitGrace, this._onLost, this._onEvent, {this.stall});

  /// Id of the dispose request (requests count from 1).
  static const _disposeId = 0;

  final Duration _exitGrace;

  /// Test seam: spawn a stalling worker ([pluginWorkerMainStalling]).
  final WorkerStall? stall;

  /// Whether the runtime gave up on this worker ([abandon]).
  bool abandoned = false;
  final void Function(_WorkerConnection, String) _onLost;
  final void Function(_WorkerConnection, WorkerMessage) _onEvent;

  final cancelFlag = calloc<Int32>();
  final _inbox = ReceivePort('plugin runtime');
  final _control = ReceivePort('plugin runtime control');
  final _toWorker = Completer<SendPort>();
  final _exited = Completer<bool>();
  final _pending = <int, Completer<WorkerMessage>>{};
  Isolate? isolate;
  bool _closing = false;
  bool _freed = false;

  /// Whether a load was ever sent: before that the worker cannot hold a
  /// sandbox, so an exit without confirmation still freed everything.
  bool _loadSent = false;

  /// The highest host request id seen (ids must increase).
  int lastHostRequestId = 0;

  Future<void> start(String pluginId) async {
    // The handshake may fail with nobody awaiting it.
    unawaited(_toWorker.future.then<void>((_) {}, onError: (Object _) {}));
    _inbox.listen(_onMessage);
    _control.listen(_onControl);
    try {
      final stall = this.stall;
      isolate = stall == null
          ? await Isolate.spawn(
              pluginWorkerMain,
              _inbox.sendPort,
              onExit: _control.sendPort,
              onError: _control.sendPort,
              debugName: 'plugin $pluginId',
            )
          : await Isolate.spawn(
              pluginWorkerMainStalling,
              (_inbox.sendPort, stall),
              onExit: _control.sendPort,
              onError: _control.sendPort,
              debugName: 'plugin $pluginId (stalling)',
            );
    } on Object catch (e) {
      final fault = PluginFault(
        PluginFaultReason.runtimeError,
        message: 'the worker could not start: $e',
      );
      _failPending(fault);
      _finish();
      throw fault;
    }
    if (_closing) {
      isolate!.kill(priority: Isolate.immediate);
      throw const PluginRuntimeDisposed();
    }
    await _toWorker.future;
  }

  /// Sends [request]; completes with its reply, or with a
  /// [PluginRuntimeException] when the worker goes away first.
  Future<WorkerMessage> request(WorkerMessage request) {
    if (_closing || _exited.isCompleted) {
      return Future.error(const PluginRuntimeDisposed());
    }
    final c = Completer<WorkerMessage>();
    _pending[request.id] = c;
    if (request is LoadRequest) _loadSent = true;
    send(request);
    return c.future;
  }

  /// Sends [message] without waiting for a reply (in order with every
  /// other message); dropped once closing.
  void send(WorkerMessage message) => _sendWire(message.toWire());

  void _sendWire(WireMessage wire) {
    if (_closing || _exited.isCompleted) return;
    unawaited(
      _toWorker.future.then((p) => p.send(wire), onError: (Object _) {}),
    );
  }

  /// Re-arms the cancel flag after a cancelled call ended without freeing
  /// the runtime. Safe: the worker runs plugin code only for a request, and
  /// none is outstanding between a call's reply and the next call.
  void rearm() {
    if (!_closing && !_exited.isCompleted) {
      golpo_qjs_flag_store(cancelFlag, 0);
    }
  }

  /// Kills the isolate at once (after a protocol violation).
  void kill() => isolate?.kill(priority: Isolate.immediate);

  void _onControl(Object? message) {
    if (message == null) {
      // onExit: always the worker's last event.
      _died('the worker exited');
      _finish();
    } else {
      // onError ([error, stack]); the isolate exits next (errors are fatal).
      _died('the worker failed: ${message is List ? message.first : message}');
    }
  }

  void _onMessage(Object? message) {
    if (_exited.isCompleted) return;
    try {
      final msg = WorkerMessage.fromWire(message);
      switch (msg) {
        case WorkerHello(:final port):
          if (_toWorker.isCompleted) {
            throw const FormatException('second hello');
          }
          _toWorker.complete(port);
          if (_closing) port.send(const DisposeRequest(_disposeId).toWire());
        case DisposedReply(:final freed):
          if (!_closing) throw const FormatException('unrequested disposed');
          _freed = freed;
        case ResultReply() || ErrorReply():
          // A fatal error reply is sent after the worker freed its runtime
          // (an abandoned worker's last word when it returns from native
          // code).
          if (msg is ErrorReply && msg.fatal) _freed = true;
          final c = _pending.remove(msg.id);
          if (c != null) {
            c.complete(msg);
          } else if (!_closing) {
            throw const FormatException('reply to no request');
          }
        case HostRequestMessage() || LogMessage() || WorkingMessage():
          if (!_closing) _onEvent(this, msg);
        default:
          throw FormatException('unexpected ${msg.type} from the worker');
      }
    } on FormatException catch (e) {
      violated(e);
    }
  }

  /// The worker broke the protocol: it is killed.
  void violated(FormatException e) {
    if (_closing || _exited.isCompleted) return;
    _died('protocol violation: ${e.message}');
    kill();
  }

  /// Fails every pending request with [error]; with [handshake] also the
  /// wait for the worker's port (only once the worker can no longer send it:
  /// a closing worker still gets its dispose request when its hello comes).
  void _failPending(PluginRuntimeException error, {bool handshake = true}) {
    final pending = [..._pending.values];
    _pending.clear();
    for (final c in pending) {
      c.completeError(error);
    }
    if (handshake && !_toWorker.isCompleted) _toWorker.completeError(error);
  }

  /// The worker is gone or going: nothing pending may wait for it.
  void _died(String why) {
    if (_closing) {
      _failPending(const PluginRuntimeDisposed());
      return;
    }
    _failPending(PluginFault(PluginFaultReason.runtimeError, message: why));
    _onLost(this, why);
  }

  void _finish() {
    if (_exited.isCompleted) return;
    _inbox.close();
    _control.close();
    calloc.free(cancelFlag);
    _exited.complete(_freed || !_loadSent);
  }

  /// Tears the worker down: interrupts running code through the cancel flag,
  /// asks the worker to free its sandbox and exit, and kills it after the
  /// grace period. Completes when the isolate has exited, with whether the
  /// worker confirmed that its native runtime was freed. Idempotent.
  Future<bool> close() {
    if (_closing || _exited.isCompleted) return _exited.future;
    _closing = true;
    golpo_qjs_flag_store(cancelFlag, 1);
    _failPending(const PluginRuntimeDisposed(), handshake: false);
    if (_toWorker.isCompleted) {
      unawaited(
        _toWorker.future.then(
          (p) => p.send(const DisposeRequest(_disposeId).toWire()),
          onError: (Object _) {},
        ),
      );
    }
    // A worker stuck in native code is killed once it returns from it.
    final grace = Timer(_exitGrace, kill);
    return _exited.future.whenComplete(grace.cancel);
  }

  /// Gives up on the worker without waiting for it (it did not confirm a
  /// cancel in time): running code is interrupted through the cancel flag,
  /// every pending request fails with [error] now, and the isolate is
  /// killed before its next event, so a worker stuck in native code still
  /// ends the event it is in (which frees its runtime, the flag being set)
  /// and runs nothing after it. A worker still running after [killDelay]
  /// is killed immediately. The cancel flag is freed only when the isolate
  /// has exited. Completes then, with whether the worker confirmed that its
  /// runtime was freed. Never blocks.
  Future<bool> abandon(
    PluginRuntimeException error,
    WatchdogClock clock,
    Duration killDelay,
  ) {
    if (_closing || _exited.isCompleted) return _exited.future;
    _closing = true;
    abandoned = true;
    golpo_qjs_flag_store(cancelFlag, 1);
    _failPending(error);
    // Null while the spawn is in progress: start() kills it on arrival.
    isolate?.kill(priority: Isolate.beforeNextEvent);
    final escalate = clock.timer(killDelay, kill);
    AbandonedWorkers._total++;
    AbandonedWorkers._running++;
    return _exited.future.then((freed) {
      escalate.cancel();
      AbandonedWorkers._running--;
      if (!freed) AbandonedWorkers._unconfirmed++;
      return freed;
    });
  }
}

/// Test seams, hidden from the package's public API (the library export
/// hides this extension; tests import `src/runtime/plugin_runtime.dart`).
extension PluginRuntimeTesting on PluginRuntime {
  /// Feeds [wire] to the main-side message handler as if the current worker
  /// had sent it. For tests of the protocol checks (forged or malformed
  /// worker messages); does nothing without a worker.
  void handleWorkerMessageForTesting(Object? wire) => _worker?._onMessage(wire);

  /// Sends [wire] to the current worker as if this side had sent it, in
  /// order with every other message. For tests of the worker's checks
  /// (late, duplicate or unknown `hostResult`); does nothing without a
  /// worker.
  void sendToWorkerForTesting(Map<String, Object?> wire) =>
      _worker?._sendWire(wire);

  /// The next worker this runtime spawns stalls as [stall] says (a worker
  /// stuck in native code, or a wedged isolate), for the abandonment tests.
  void stallNextWorkerForTesting(WorkerStall stall) => _nextStall = stall;
}
