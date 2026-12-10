/// The plugin worker isolate (design D2): owns exactly one QuickJS sandbox
/// for one plugin. The native sandbox handle is created, used and freed
/// only here; the main isolate talks to it through [worker_protocol.dart]
/// messages and shares only the native cancel flag.
library;

import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';

import '../install/package_integrity.dart';
import '../native/quickjs_bindings.dart';
import '../policy.dart';
import 'quickjs_sandbox.dart';
import 'runtime_errors.dart';
import 'worker_protocol.dart';

/// Entry point of a worker isolate. [toMain] receives a [WorkerHello] first,
/// then one reply per request, and [DisposedReply] last.
void pluginWorkerMain(SendPort toMain) {
  final inbox = ReceivePort('plugin worker');
  final worker = _Worker(toMain);
  toMain.send(WorkerHello(inbox.sendPort).toWire());
  inbox.listen((wire) {
    final msg = WorkerMessage.fromWire(wire);
    switch (msg) {
      case LoadRequest():
        worker.load(msg);
      case CallRequest():
        worker.call(msg);
      case DisposeRequest():
        inbox.close();
        final freed = worker.release();
        Isolate.exit(toMain, DisposedReply(msg.id, freed: freed).toWire());
      default:
        throw StateError('unexpected ${msg.type} message in a worker');
    }
  });
}

final class _Worker {
  _Worker(this.toMain);

  final SendPort toMain;
  QuickJsSandbox? _sandbox;
  SandboxLimits? _limits;

  void _reply(WorkerMessage m) => toMain.send(m.toWire());

  void _fail(int id, PluginRuntimeException error, {required bool fatal}) {
    if (fatal) release();
    _reply(ErrorReply(id, error, fatal: fatal));
  }

  /// Frees the sandbox, if any. True when nothing is left allocated.
  bool release() {
    final sb = _sandbox;
    _sandbox = null;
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

    // 2. Create the runtime under the limits and evaluate the bundle once.
    final QuickJsSandbox sb;
    try {
      sb = QuickJsSandbox.create(
        memoryLimit: req.limits.memoryBytes,
        maxStackSize: req.limits.stackBytes,
        cancelFlag: Pointer<Int32>.fromAddress(req.cancelFlagAddress),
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
    final evaluated = sb.evalBytes(bytes);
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

  /// Minimal synchronous call (task 2.5): runs [CallRequest.entryPoint] and
  /// the plugin's own promise jobs to completion under a fresh CPU budget.
  /// Host requests, deadlines and cancellation of a single call are task
  /// 2.6/2.7.
  void call(CallRequest req) {
    final sb = _sandbox;
    final limits = _limits;
    if (sb == null || limits == null) {
      _fail(
        req.id,
        const PluginFault(
          PluginFaultReason.runtimeError,
          message: 'no runtime is loaded',
        ),
        fatal: false,
      );
      return;
    }
    final budget = sb.setBudget(limits.cpuBudget);
    var r = budget == GOLPO_QJS_OK
        ? sb.call(req.entryPoint, req.argsJson)
        : SandboxResult(budget, null, '', 'budget not set', '');
    while (r.code == GOLPO_QJS_PENDING) {
      final (jobs, executed) = sb.runJobs();
      if (jobs.code != GOLPO_QJS_OK) {
        r = jobs;
        break;
      }
      r = sb.poll();
      if (r.code == GOLPO_QJS_PENDING && executed == 0) {
        // Only a host operation (task 2.6) could settle it now.
        _fail(
          req.id,
          PluginFault(
            PluginFaultReason.runtimeError,
            entryPoint: req.entryPoint,
            message: 'the call waits on something nothing will settle',
          ),
          fatal: false,
        );
        return;
      }
    }
    switch (r.code) {
      case GOLPO_QJS_OK:
        _reply(ResultReply(req.id, json: r.json));
      case GOLPO_QJS_E_REJECTED:
        _fail(
          req.id,
          PluginFault(
            switch (r.reason) {
              GOLPO_QJS_REASON_TOO_DEEP ||
              GOLPO_QJS_REASON_TOO_MANY_ITEMS ||
              GOLPO_QJS_REASON_TOO_LARGE => PluginFaultReason.outputLimit,
              _ => PluginFaultReason.invalidOutput,
            },
            entryPoint: req.entryPoint,
            message: '${r.message} at ${r.path}',
          ),
          fatal: false,
        );
      case GOLPO_QJS_E_NOT_FOUND:
        _fail(
          req.id,
          PluginFault(
            PluginFaultReason.missingEntryPoint,
            entryPoint: req.entryPoint,
            message: r.message,
          ),
          fatal: false,
        );
      default:
        final fault = _faultOf(sb, r, entryPoint: req.entryPoint);
        // Design D4: never resume a runtime that faulted.
        _fail(req.id, fault, fatal: sb.fault != GOLPO_QJS_OK);
    }
  }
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
    // Cancelled (the runtime is being torn down), internal engine errors
    // and caller errors.
    _ => PluginFaultReason.runtimeError,
  };
  final text = [r.name, r.message].where((s) => s.isNotEmpty).join(': ');
  return PluginFault(reason, entryPoint: entryPoint, message: text);
}
