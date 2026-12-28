/// The plugin worker isolate (design D2): owns exactly one QuickJS sandbox
/// for one plugin. The native sandbox handle is created, used and freed
/// only here; the main isolate talks to it through [worker_protocol.dart]
/// messages and shares only the native cancel flag.
///
/// Calls (design D3, promise bridging): the worker invokes the entry point,
/// then pumps pending promise jobs; after every entry into the sandbox it
/// drains the shim's host-request queue, posting `host` messages for async
/// members and `log` messages for `host.log.*`. While the entry promise is
/// pending and host requests are outstanding the worker returns to its
/// event loop and waits for `hostResult` / `hostError` (or `cancel`);
/// settling a request runs the plugin again. A promise with no pending job
/// and no outstanding host request can never settle and ends the call at
/// once. One call at a time.
///
/// Host members that only compute on their arguments ([workerHostMembers])
/// are answered here, one per event: the main isolate, which draws the
/// picture, never does that work, and a cancel is seen between two of them.
/// The time is the call's wall-clock time, not its CPU budget (which is
/// interpreter time).
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';

import '../install/package_integrity.dart';
import '../native/quickjs_bindings.dart';
import '../policy.dart';
import '../services/host_api.dart' show hostLogMembers;
import '../services/plugin_crypto_service.dart';
import 'host_bridge.dart';
import 'host_work.dart';
import 'quickjs_sandbox.dart';
import 'runtime_errors.dart';
import 'worker_protocol.dart';

/// Entry point of a worker isolate. [toMain] receives a [WorkerHello] first,
/// then one reply per request (with `host` and `log` messages of a call
/// before its reply), and [DisposedReply] last.
void pluginWorkerMain(SendPort toMain) {
  final inbox = ReceivePort('plugin worker');
  final worker = _Worker(toMain);
  toMain.send(WorkerHello(inbox.sendPort).toWire());
  inbox.listen((wire) {
    // The main isolate is trusted; a malformed message is a host bug and
    // kills this isolate (the main side then sees it exit).
    final msg = WorkerMessage.fromWire(wire);
    switch (msg) {
      case LoadRequest():
        worker.load(msg);
      case CallRequest():
        worker.call(msg);
      case HostResultMessage(:final callId, :final json):
        worker.hostSettled(callId, msg.id, ok: true, json: json);
      case HostErrorMessage(:final callId, :final errorJson):
        worker.hostSettled(callId, msg.id, ok: false, json: errorJson);
      case CancelRequest():
        worker.cancel(msg.id);
      case DisposeRequest():
        inbox.close();
        final freed = worker.release();
        Isolate.exit(toMain, DisposedReply(msg.id, freed: freed).toWire());
      default:
        throw StateError('unexpected ${msg.type} message in a worker');
    }
  });
}

/// A worker that stalls, for the watchdog's abandonment tests (task 2.7):
/// before evaluating a bundle ([WorkerStall.beforeLoad]) and before entering
/// an entry point ([WorkerStall.beforeCall]) it blocks its thread, in a
/// native sleep (like a native call that ignores the interrupt and returns
/// later) or, with [WorkerStall.spin], in a Dart loop that only an
/// immediate kill ends (a wedged isolate). Spawned only through the
/// runtime's test seam; not exported from the package.
void pluginWorkerMainStalling((SendPort, WorkerStall) args) {
  _stall = args.$2;
  pluginWorkerMain(args.$1);
}

/// How a test worker stalls; see [pluginWorkerMainStalling].
final class WorkerStall {
  const WorkerStall({
    this.beforeLoad = Duration.zero,
    this.beforeCall = Duration.zero,
    this.spin = false,
    this.reached,
  });

  final Duration beforeLoad;
  final Duration beforeCall;
  final bool spin;

  /// Receives `'load'` or `'call'` when the worker reaches that stall
  /// point: for a call, after its cancel check and just before plugin code
  /// runs, so a cancel the test makes from then on interrupts running code.
  final SendPort? reached;
}

/// Set only in a worker spawned by [pluginWorkerMainStalling].
WorkerStall? _stall;

void _stallFor(String stage, Duration Function(WorkerStall) which) {
  final stall = _stall;
  if (stall == null) return;
  stall.reached?.send(stage);
  final d = which(stall);
  if (d <= Duration.zero) return;
  if (!stall.spin) {
    sleep(d);
    return;
  }
  final watch = Stopwatch()..start();
  while (watch.elapsed < d) {
    // Busy: the VM still polls for an immediate kill on the back edge.
  }
}

/// The `host.log.*` members, always installed first (indices 0..3).
const _logMembers = hostLogMembers;

const _pending = GOLPO_QJS_PENDING;

/// The log accounting of a bundle load or of one call.
class _Slot {
  _Slot(this.id);

  /// The call id, or 0 for the bundle load.
  final int id;
  int logs = 0;
  int dropped = 0;
}

/// The call in flight.
final class _Call extends _Slot {
  _Call(super.id, this.entryPoint);

  final String entryPoint;

  /// Host requests posted to the main isolate and not yet settled.
  final posted = <int>{};

  /// Host requests this worker computes itself, in order (also in [posted]).
  final local = Queue<HostRequestRecord>();

  /// Whether the main isolate was told that [local] is being worked on.
  bool working = false;

  /// Forgets [local] and frees its arguments.
  void dropLocal() {
    for (final r in local) {
      r.nativeArgs?.free();
    }
    local.clear();
  }
}

final class _Worker {
  _Worker(this.toMain);

  final SendPort toMain;
  QuickJsSandbox? _sandbox;
  SandboxLimits? _limits;
  Pointer<Int32> _flag = nullptr;
  List<String> _members = const [];
  _Call? _active;

  /// The indices of [workerHostMembers] in [_members].
  Set<int> _localMembers = const {};
  final _hasher = CryptoHasher();

  void _reply(WorkerMessage m) => toMain.send(m.toWire());

  void _fail(int id, PluginRuntimeException error, {required bool fatal}) {
    if (fatal) release();
    _reply(ErrorReply(id, error, fatal: fatal));
  }

  /// Whether the main isolate has asked running code to stop.
  bool get _cancelling => golpo_qjs_flag_load(_flag) != 0;

  /// Frees the sandbox, if any. True when nothing is left allocated.
  bool release() {
    final sb = _sandbox;
    _sandbox = null;
    _active?.dropLocal();
    _active = null;
    return sb == null || sb.free() == GOLPO_QJS_OK;
  }

  void load(LoadRequest req) {
    if (_sandbox != null) {
      _fail(
        req.id,
        const PluginFault(
          PluginFaultReason.runtimeError,
          message: 'the worker already holds a runtime',
        ),
        fatal: false,
      );
      return;
    }
    _stallFor('load', (s) => s.beforeLoad);
    // 1. Read the stored bundle once and hash exactly the bytes that will be
    //    evaluated (no window between check and use).
    final Uint8List bytes;
    try {
      bytes = _readBundle(req.bundlePath);
    } on PluginDamaged catch (damaged) {
      _fail(req.id, damaged, fatal: true);
      return;
    }
    final actual = hexOf(const DartSha256().hashSync(bytes).bytes);
    if (!constantTimeEquals(actual, req.expectedSha256)) {
      _fail(
        req.id,
        const PluginDamaged(
          PackageError(
            PackageErrorCode.packageHashMismatch,
            field: 'bundle.sha256',
            detail: 'the stored bundle does not match its installed hash',
          ),
        ),
        fatal: true,
      );
      return;
    }

    // 2. Create the runtime under the limits, install the host bridge
    //    before any plugin code exists, and evaluate the bundle once.
    final QuickJsSandbox sb;
    _flag = Pointer<Int32>.fromAddress(req.cancelFlagAddress);
    try {
      sb = QuickJsSandbox.create(
        memoryLimit: req.limits.memoryBytes,
        maxStackSize: req.limits.stackBytes,
        cancelFlag: _flag,
        cpuBudget: req.limits.cpuBudget,
      );
    } on SandboxCreateException catch (e) {
      _fail(
        req.id,
        PluginFault(PluginFaultReason.runtimeError, message: '$e'),
        fatal: true,
      );
      return;
    }
    _sandbox = sb;
    _limits = req.limits;
    _members = [..._logMembers, ...req.hostMembers];
    _localMembers = {
      for (final (i, name) in _members.indexed)
        if (workerHostMembers.contains(name)) i,
    };
    for (final (i, name) in _members.indexed) {
      final kind = i < _logMembers.length
          ? GOLPO_QJS_HOST_NOTIFY
          : GOLPO_QJS_HOST_ASYNC;
      if (sb.defineHost(name, kind) != GOLPO_QJS_OK) {
        _fail(
          req.id,
          PluginFault(
            PluginFaultReason.runtimeError,
            message: 'host member $name could not be defined',
          ),
          fatal: true,
        );
        return;
      }
    }
    for (final MapEntry(key: name, :value) in req.hostValues.entries) {
      if (sb.defineHostValue(name, value) != GOLPO_QJS_OK) {
        _fail(
          req.id,
          PluginFault(
            PluginFaultReason.runtimeError,
            message: 'host value $name could not be defined',
          ),
          fatal: true,
        );
        return;
      }
    }
    final installed = sb.installHost(apiVersion: req.apiVersion);
    if (installed.code != GOLPO_QJS_OK) {
      _fail(req.id, _faultOf(sb, installed), fatal: true);
      return;
    }
    final slot = _Slot(0);
    final evaluated = sb.evalBytes(bytes);
    // Top-level code cannot await, so a host request it made has nobody
    // waiting for its answer: it is dropped (its promise never settles).
    // Its log entries are delivered.
    _drain(slot, null);
    sb.abandon();
    _flushDropped(slot);
    // The completion value of the script is ignored: a refused value
    // (REJECTED, e.g. a bundle ending in a function expression) is not a
    // failure, and the serializer never runs plugin code.
    if (evaluated.code != GOLPO_QJS_OK &&
        evaluated.code != GOLPO_QJS_E_REJECTED) {
      _fail(req.id, _faultOf(sb, evaluated), fatal: true);
      return;
    }

    // 3. Every required entry point must be an own data property of the
    //    global object holding a function, inspected without running code.
    for (final name in req.entryPoints) {
      final (r, kind) = sb.inspectGlobal(name);
      if (r.code != GOLPO_QJS_OK) {
        _fail(req.id, _faultOf(sb, r), fatal: true);
        return;
      }
      if (kind != GlobalKind.function) {
        _fail(
          req.id,
          PluginFault(
            PluginFaultReason.missingEntryPoint,
            entryPoint: name,
            message: switch (kind) {
              GlobalKind.absent => '$name is not defined by the bundle',
              GlobalKind.accessor => '$name is an accessor, not a function',
              _ => '$name is not a function',
            },
          ),
          fatal: true,
        );
        return;
      }
    }
    _reply(ResultReply(req.id));
  }

  /// Starts call [req] under a fresh CPU budget and pumps it as far as it
  /// goes without the host.
  void call(CallRequest req) {
    final sb = _sandbox;
    final limits = _limits;
    if (sb == null || limits == null || _active != null) {
      _fail(
        req.id,
        PluginFault(
          PluginFaultReason.runtimeError,
          entryPoint: req.entryPoint,
          message: _active != null
              ? 'a call is already in flight'
              : 'no runtime is loaded',
        ),
        fatal: false,
      );
      return;
    }
    final c = _Call(req.id, req.entryPoint);
    _active = c;
    // Cancelled before it started: run nothing.
    if (_cancelling) {
      _end(c, ErrorReply(c.id, const PluginCallCancelled(), fatal: false));
      return;
    }
    _stallFor('call', (s) => s.beforeCall);
    final budget = sb.setBudget(limits.cpuBudget);
    final r = budget == GOLPO_QJS_OK
        ? sb.call(req.entryPoint, req.argsJson)
        : SandboxResult(budget, null, '', 'budget not set', '');
    _pump(c, r);
  }

  /// A `hostResult` / `hostError` for host request [id] of call [callId].
  /// Anything that does not match a request posted for the call in flight
  /// (late, duplicate, for a cancelled or finished call) is ignored.
  void hostSettled(
    int callId,
    int id, {
    required bool ok,
    required String json,
  }) {
    final c = _active;
    final sb = _sandbox;
    if (c == null || sb == null || c.id != callId) return;
    _settle(c, sb, id, ok: ok, json: json);
  }

  /// Settles host request [id] of [c], unless it is not outstanding.
  void _settle(
    _Call c,
    QuickJsSandbox sb,
    int id, {
    required bool ok,
    required String json,
  }) {
    if (!c.posted.remove(id)) return;
    if (_cancelling) {
      _cancelled(c);
      return;
    }
    var r = sb.settleHost(id, ok: ok, json: json);
    if (r.code == GOLPO_QJS_E_INVALID_ARGUMENT) {
      // The strict reader refused the host's value (limits): the plugin's
      // promise rejects instead, with the reason a plugin's own oversized
      // value gets.
      final reason = _isLimit(r.reason)
          ? PluginFaultReason.outputLimit
          : PluginFaultReason.invalidOutput;
      r = sb.settleHost(
        id,
        ok: false,
        json: HostErrorMessage(
          id,
          callId: c.id,
          code: 'plugin-fault',
          reason: reason.wireName,
          message: 'the host result was refused: ${r.message} at ${r.path}',
        ).errorJson,
      );
    }
    if (r.code == GOLPO_QJS_E_NOT_FOUND) return;
    _pump(c, r.code == GOLPO_QJS_OK ? _pendingResult : r);
  }

  /// Computes the first of [c]'s local requests and settles it. The next one
  /// gets an event of its own, so that messages (a cancel, the answer of
  /// another host call) are handled in between.
  void _computeNext(_Call c) {
    final sb = _sandbox;
    if (!identical(_active, c) || sb == null) return;
    if (_cancelling) {
      _cancelled(c);
      return;
    }
    final r = c.local.removeFirst();
    try {
      final String value;
      try {
        value = switch (_members[r.member]) {
          'crypto.sha256' =>
            r.nativeArgs?.use(_hasher.sha256) ??
                PluginCryptoService.sha256Call(
                  jsonDecode(r.argsJson) as List<Object?>,
                ),
          final other => throw StateError('$other is not computed here'),
        };
      } finally {
        r.nativeArgs?.free();
      }
      _settle(c, sb, r.id, ok: true, json: jsonEncode([value]));
    } on HostCallError catch (e) {
      final error = HostErrorMessage(
        r.id,
        callId: c.id,
        code: e.code,
        message: e.message,
        reason: e.reason,
        retryAfterSeconds: e.retryAfterSeconds,
      );
      _settle(c, sb, r.id, ok: false, json: error.errorJson);
    }
    // Settling ran the plugin: the call may have ended or asked for more.
    if (!identical(_active, c)) return;
    if (c.local.isEmpty) {
      c.working = false;
      _reply(WorkingMessage(c.id, busy: false));
    } else {
      Timer.run(() => _computeNext(c));
    }
  }

  /// A `cancel` for call [callId]; ignored unless it is in flight (it may
  /// have ended while the request travelled).
  void cancel(int callId) {
    final c = _active;
    if (c != null && c.id == callId) _cancelled(c);
  }

  void _cancelled(_Call c) =>
      _end(c, ErrorReply(c.id, const PluginCallCancelled(), fatal: false));

  /// Runs [c] until its promise settles, it must wait for the host, or it
  /// can never settle. [r] is the outcome of the last entry.
  void _pump(_Call c, SandboxResult r) {
    final sb = _sandbox!;
    var last = r;
    while (true) {
      _drain(c, c);
      if (last.code != _pending) {
        _settled(c, last);
        return;
      }
      final (jobs, executed) = sb.runJobs();
      _drain(c, c);
      if (jobs.code != GOLPO_QJS_OK) {
        _settled(c, jobs);
        return;
      }
      last = sb.poll();
      if (last.code == _pending && executed == 0) {
        if (sb.hostOutstanding > 0) return; // wait for the host
        _end(
          c,
          ErrorReply(
            c.id,
            PluginFault(
              PluginFaultReason.timeout,
              entryPoint: c.entryPoint,
              message:
                  'the call can never settle: no promise job is pending and '
                  'no host request is outstanding',
            ),
            fatal: false,
          ),
        );
        return;
      }
    }
  }

  /// Ends [c] with the settled outcome [r].
  void _settled(_Call c, SandboxResult r) {
    final sb = _sandbox!;
    final entryPoint = c.entryPoint;
    switch (r.code) {
      case GOLPO_QJS_OK:
        _end(c, ResultReply(c.id, json: r.json));
      case GOLPO_QJS_E_REJECTED:
        _end(
          c,
          ErrorReply(
            c.id,
            PluginFault(
              _isLimit(r.reason)
                  ? PluginFaultReason.outputLimit
                  : PluginFaultReason.invalidOutput,
              entryPoint: entryPoint,
              message: _cut('${r.message} at ${r.path}'),
            ),
            fatal: false,
          ),
        );
      case GOLPO_QJS_E_NOT_FOUND:
        _end(
          c,
          ErrorReply(
            c.id,
            PluginFault(
              PluginFaultReason.missingEntryPoint,
              entryPoint: entryPoint,
              message: r.message,
            ),
            fatal: false,
          ),
        );
      case GOLPO_QJS_E_EXCEPTION:
        // A thrown value or rejection is a plugin error: the runtime stays.
        _end(
          c,
          ErrorReply(
            c.id,
            PluginFault(
              PluginFaultReason.exception,
              entryPoint: entryPoint,
              message: _cut(
                [r.name, r.message].where((s) => s.isNotEmpty).join(': '),
              ),
              thrown: _thrownOf(r),
            ),
            fatal: false,
          ),
        );
      case GOLPO_QJS_E_INVALID_ARGUMENT:
        // The host's own call arguments were refused; nothing ran.
        _end(
          c,
          ErrorReply(
            c.id,
            PluginFault(
              PluginFaultReason.runtimeError,
              entryPoint: entryPoint,
              message: _cut(
                'call arguments refused: ${r.message} at ${r.path}',
              ),
            ),
            fatal: false,
          ),
        );
      default:
        // Design D4: never resume a runtime that faulted.
        final fault = _faultOf(sb, r, entryPoint: entryPoint);
        _end(c, ErrorReply(c.id, fault, fatal: sb.fault != GOLPO_QJS_OK));
    }
  }

  /// Finishes [c] with [reply]: every outstanding host request and the
  /// kept promise are dropped (late answers find nothing), dropped log
  /// entries are reported, and the runtime is freed for a fatal reply.
  void _end(_Call c, WorkerMessage reply) {
    if (!identical(_active, c)) return;
    _active = null;
    c.dropLocal();
    final sb = _sandbox;
    final fatal = reply is ErrorReply && reply.fatal;
    if (sb != null && !fatal) sb.abandon();
    _flushDropped(c);
    if (fatal) release();
    _reply(reply);
  }

  /// Takes every queued host request: async ones are posted for [call]
  /// (dropped when there is none: the bundle load), log entries are
  /// delivered under [slot]'s bound.
  void _drain(_Slot slot, _Call? call) {
    final sb = _sandbox;
    if (sb == null) return;
    while (true) {
      final r = sb.nextHostRequest(nativeMembers: _localMembers);
      if (r == null) break;
      if (r.member < 0 || r.member >= _members.length) continue;
      final member = _members[r.member];
      if (r.kind == GOLPO_QJS_HOST_NOTIFY) {
        _log(slot, member, r);
      } else if (call != null) {
        call.posted.add(r.id);
        if (_localMembers.contains(r.member)) {
          call.local.add(r);
          if (!call.working) {
            call.working = true;
            _reply(WorkingMessage(call.id, busy: true));
            Timer.run(() => _computeNext(call));
          }
          continue;
        }
        _reply(
          HostRequestMessage(
            r.id,
            callId: call.id,
            member: member,
            argsJson: r.argsJson,
          ),
        );
      } else {
        r.nativeArgs?.free();
      }
    }
    slot.dropped += sb.takeDroppedNotifications();
  }

  void _log(_Slot slot, String member, HostRequestRecord r) {
    if (slot.logs >= maxLogEntriesPerCall) {
      slot.dropped++;
      return;
    }
    slot.logs++;
    final level = PluginLogLevel.values.byName(member.substring(4));
    final args = jsonDecode(r.argsJson) as List<Object?>;
    final first = args.isEmpty ? null : args.first;
    var message = switch (first) {
      _ when r.flags & GOLPO_QJS_HOST_FLAG_REFUSED != 0 =>
        '[the log message could not be recorded]',
      null => '',
      final String s => s,
      final other => jsonEncode(other),
    };
    final truncated = r.flags & GOLPO_QJS_HOST_FLAG_TRUNCATED != 0;
    String? fields;
    var fieldsDropped = r.flags & GOLPO_QJS_HOST_FLAG_FIELDS_DROPPED != 0;
    if (args.length > 1) {
      final f = args[1];
      if (f is Map<String, Object?>) {
        final text = jsonEncode(f);
        if (text.length <= maxLogFieldsChars) {
          fields = text;
        } else {
          fieldsDropped = true;
        }
      } else if (f != null) {
        fieldsDropped = true;
      }
    }
    if (fieldsDropped) message = '$message [fields omitted]';
    if (truncated || message.length > maxLogMessageChars) {
      message = '${_prefix(message, maxLogMessageChars - 1)}…';
    }
    _reply(
      LogMessage(slot.id, level: level, message: message, fieldsJson: fields),
    );
  }

  /// Reports how many log entries [slot] dropped, once.
  void _flushDropped(_Slot slot) {
    final sb = _sandbox;
    if (sb != null) slot.dropped += sb.takeDroppedNotifications();
    if (slot.dropped == 0) return;
    _reply(
      LogMessage(
        slot.id,
        level: PluginLogLevel.warn,
        message: '',
        dropped: slot.dropped,
      ),
    );
    slot.dropped = 0;
  }
}

final _pendingResult = SandboxResult(GOLPO_QJS_PENDING, null, '', '', '');

bool _isLimit(int reason) =>
    reason == GOLPO_QJS_REASON_TOO_DEEP ||
    reason == GOLPO_QJS_REASON_TOO_MANY_ITEMS ||
    reason == GOLPO_QJS_REASON_TOO_LARGE;

/// At most [max] UTF-16 units of [s], never ending inside a surrogate pair.
String _prefix(String s, int max) {
  if (s.length <= max) return s;
  var n = max;
  final last = s.codeUnitAt(n - 1);
  if (last >= 0xD800 && last <= 0xDBFF) n--;
  return s.substring(0, n);
}

String _cut(String s) => _prefix(s, maxWorkerErrorChars);

/// The error-taxonomy record of a thrown value (shim API version 5): only a
/// genuine `host.PluginError` has one (with its `origin`).
PluginThrown _thrownOf(SandboxResult r) {
  String? code;
  String? reason;
  num? retry;
  PluginErrorOrigin? origin;
  Map<String, Object?>? preparing;
  final json = r.json;
  if (json != null) {
    final d = jsonDecode(json);
    if (d is Map<String, Object?>) {
      if (d['origin'] case final String s) {
        origin = PluginErrorOrigin.fromWireName(s);
      }
      if (origin != null) {
        if (d['code'] case final String s) code = s;
        if (d['reason'] case final String s) reason = s;
        if (d['retryAfterSeconds'] case final num n) retry = n;
        if (d['preparing'] case final Map<String, Object?> p) {
          preparing = preparingFromRecord(p);
        }
      }
    }
  }
  return PluginThrown(
    name: r.name,
    message: r.message,
    code: code,
    reason: reason,
    retryAfterSeconds: retry,
    origin: origin,
    preparing: preparing,
  );
}

/// The stored bundle bytes. Throws [PluginDamaged] when they cannot be used.
Uint8List _readBundle(String path) {
  try {
    final file = File(path).openSync();
    try {
      final length = file.lengthSync();
      if (length > maxPackageBytes) {
        throw const PluginDamaged(
          PackageError(
            PackageErrorCode.packageTooLarge,
            field: 'bundle',
            detail: 'the stored bundle is larger than the package limit',
          ),
        );
      }
      final bytes = file.readSync(length);
      // A file that grew after lengthSync is not the installed bundle.
      if (bytes.length != length || file.readSync(1).isNotEmpty) {
        throw const PluginDamaged(
          PackageError(
            PackageErrorCode.packageHashMismatch,
            field: 'bundle.sha256',
            detail: 'the stored bundle changed while it was read',
          ),
        );
      }
      return bytes;
    } finally {
      file.closeSync();
    }
  } on FileSystemException {
    throw const PluginDamaged(
      PackageError(
        PackageErrorCode.packageUnreadable,
        field: 'bundle',
        detail: 'the stored bundle cannot be read',
      ),
    );
  }
}

/// Maps a failed shim outcome to a plugin fault.
PluginFault _faultOf(QuickJsSandbox sb, SandboxResult r, {String? entryPoint}) {
  final code = r.code == GOLPO_QJS_E_FAULTED ? sb.fault : r.code;
  final reason = switch (code) {
    GOLPO_QJS_E_CPU_BUDGET => PluginFaultReason.cpuLimit,
    GOLPO_QJS_E_MEMORY || GOLPO_QJS_E_STACK => PluginFaultReason.memoryLimit,
    GOLPO_QJS_E_EXCEPTION => PluginFaultReason.exception,
    // Cancelled (the runtime is being torn down, or the call was cancelled
    // while running), internal engine errors and caller errors.
    _ => PluginFaultReason.runtimeError,
  };
  final text = [r.name, r.message].where((s) => s.isNotEmpty).join(': ');
  return PluginFault(reason, entryPoint: entryPoint, message: _cut(text));
}
