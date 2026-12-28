/// A small, safe Dart owner of one shim sandbox (one QuickJS runtime and
/// context, `native/golpo_qjs.h`).
///
/// Used only inside a plugin's worker isolate (`plugin_worker.dart`): the
/// native handle never leaves the isolate that created it. The sandbox is
/// freed exactly once, by [QuickJsSandbox.free]; a [NativeFinalizer] frees it
/// as a backstop if the owner is dropped without freeing (for example when
/// the worker isolate dies).
///
/// Why the backstop cannot race with the worker (review of task 2.5): the
/// finalizer is attached to the [QuickJsSandbox] object, which only the
/// worker isolate references, and runs only once that object is
/// unreachable. The object is [Finalizable], so it stays reachable for the
/// whole of every method that passes its handle to native code: no
/// finalizer can run while a shim entry point is executing. An explicit
/// [QuickJsSandbox.free] detaches it after the shim confirmed the free, and
/// the shim's own busy flag turns any overlap into a refusal
/// (`GOLPO_QJS_E_STATE`: leak, never a double free). A worker killed while
/// inside a native call dies only after that call returns.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../native/quickjs_bindings.dart';
import '../policy.dart';

/// Outcome of one shim entry point.
final class SandboxResult {
  SandboxResult(
    this.code,
    this.json,
    this.name,
    this.message,
    this.stack, {
    this.reason = GOLPO_QJS_REASON_NONE,
    this.detail = GOLPO_QJS_DETAIL_NONE,
    this.path,
  });

  /// A `GOLPO_QJS_*` status code.
  final int code;

  /// JSON text of the value on [GOLPO_QJS_OK]; null when it has no JSON form.
  final String? json;

  /// The thrown error's name, message and stack ('' when absent).
  final String name;
  final String message;
  final String stack;

  /// Why a value was refused (`GOLPO_QJS_REASON_*`), with the kind of an
  /// unsupported value (`GOLPO_QJS_DETAIL_*`) and the path where it was
  /// found (null when nothing was refused).
  final int reason;
  final int detail;
  final String? path;

  /// The decoded JSON value (requires [json]).
  Object? get value => jsonDecode(json!);

  @override
  String toString() =>
      'SandboxResult(code: $code, json: $json, name: $name, '
      'message: $message, stack: $stack, reason: $reason, detail: $detail, '
      'path: $path)';
}

/// What an own property of the sandbox's global object holds (see
/// `golpo_qjs_inspect_global`).
enum GlobalKind {
  absent,
  function,
  accessor,
  notFunction;

  static GlobalKind _of(int kind) => switch (kind) {
    GOLPO_QJS_GLOBAL_FUNCTION => function,
    GOLPO_QJS_GLOBAL_ACCESSOR => accessor,
    GOLPO_QJS_GLOBAL_NOT_FUNCTION => notFunction,
    _ => absent,
  };
}

/// Bytes in native memory (no terminating NUL), freed by [free].
final class NativeBytes {
  NativeBytes(String s) : this.raw(utf8.encode(s));

  NativeBytes.raw(Uint8List bytes)
    : length = bytes.length,
      pointer = malloc<Uint8>(bytes.isEmpty ? 1 : bytes.length) {
    pointer.asTypedList(length).setAll(0, bytes);
  }

  final int length;
  final Pointer<Uint8> pointer;

  Pointer<Char> get chars => pointer.cast<Char>();

  void free() => malloc.free(pointer);
}

String? _text(Pointer<Char> p, int len) => p == nullptr
    ? null
    : utf8.decode(p.cast<Uint8>().asTypedList(len), allowMalformed: true);

/// Thrown when the shim cannot create a sandbox (invalid limits or no
/// memory).
final class SandboxCreateException implements Exception {
  const SandboxCreateException();

  @override
  String toString() => 'SandboxCreateException: golpo_qjs_sandbox_new failed';
}

/// One sandbox, driven synchronously on the isolate that created it.
final class QuickJsSandbox implements Finalizable {
  QuickJsSandbox._(this.handle);

  /// Creates a sandbox with the given limits (defaults from `policy.dart`)
  /// and starts a CPU budget of [cpuBudget]. [cancelFlag] is a 4-byte
  /// aligned native int32 that must outlive the sandbox; any non-zero value
  /// interrupts running code. Throws [SandboxCreateException].
  factory QuickJsSandbox.create({
    int memoryLimit = pluginHeapLimitBytes,
    int maxStackSize = pluginStackLimitBytes,
    Pointer<Int32>? cancelFlag,
    Duration cpuBudget = pluginCpuBudget,
  }) {
    final h = golpo_qjs_sandbox_new(
      memoryLimit,
      maxStackSize,
      cancelFlag ?? nullptr,
    );
    if (h == nullptr) throw const SandboxCreateException();
    final s = QuickJsSandbox._(h);
    _finalizer.attach(s, h.cast(), detach: s);
    if (s.setBudget(cpuBudget) != GOLPO_QJS_OK) {
      s.free();
      throw const SandboxCreateException();
    }
    return s;
  }

  static final _finalizer = NativeFinalizer(
    Native.addressOf<NativeFunction<Void Function(Pointer<Void>)>>(
      golpo_qjs_sandbox_finalize,
    ),
  );

  /// The native handle. Valid until [free]; never send it to another
  /// isolate.
  final Pointer<golpo_qjs_sandbox> handle;
  bool _freed = false;

  /// Whether [free] has run.
  bool get isFreed => _freed;

  /// Starts a new CPU budget (status code).
  int setBudget(Duration budget) =>
      golpo_qjs_set_cpu_budget(_live, budget.inMicroseconds);

  Duration get cpuUsed => Duration(microseconds: golpo_qjs_cpu_used_us(_live));

  /// The sticky fault (`GOLPO_QJS_OK` while healthy).
  int get fault => golpo_qjs_sandbox_fault(_live);

  Pointer<golpo_qjs_sandbox> get _live {
    _checkLive();
    return handle;
  }

  void _checkLive() {
    if (_freed) throw StateError('the sandbox was freed');
  }

  // A Finalizable `this` stays alive until the method returns, so the
  // finalizer cannot free the sandbox during a native call.
  SandboxResult _run(int Function(Pointer<golpo_qjs_result>) entry) {
    _checkLive();
    final out = calloc<golpo_qjs_result>();
    try {
      final code = entry(out);
      final r = out.ref;
      if (r.code != code) {
        throw StateError('result code ${r.code} != returned $code');
      }
      return SandboxResult(
        code,
        _text(r.json, r.json_len),
        _text(r.error_name, r.error_name_len) ?? '',
        _text(r.error_message, r.error_message_len) ?? '',
        _text(r.error_stack, r.error_stack_len) ?? '',
        reason: r.reason,
        detail: r.detail,
        path: _text(r.error_path, r.error_path_len),
      );
    } finally {
      golpo_qjs_result_free(out);
      calloc.free(out);
    }
  }

  /// Evaluates [source] (UTF-8 bytes) as a classic script.
  SandboxResult evalBytes(
    Uint8List source, {
    String file = 'bundle.js',
    bool strict = true,
  }) {
    final src = NativeBytes.raw(source);
    final name = NativeBytes(file);
    try {
      return _run(
        (out) => golpo_qjs_eval(
          handle,
          src.chars,
          src.length,
          name.chars,
          name.length,
          strict ? GOLPO_QJS_EVAL_STRICT : 0,
          out,
        ),
      );
    } finally {
      src.free();
      name.free();
    }
  }

  /// Evaluates [source] as a classic script.
  SandboxResult eval(
    String source, {
    String file = 'test.js',
    bool strict = true,
  }) => evalBytes(utf8.encode(source), file: file, strict: strict);

  /// Calls the global function [name] with a JSON array of arguments.
  SandboxResult call(String name, [String argsJson = '[]']) {
    final n = NativeBytes(name);
    final a = NativeBytes(argsJson);
    try {
      return _run(
        (out) =>
            golpo_qjs_call(handle, n.chars, n.length, a.chars, a.length, out),
      );
    } finally {
      n.free();
      a.free();
    }
  }

  /// Classifies the global [name] without running plugin code. The kind is
  /// [GlobalKind.absent] unless the result code is `GOLPO_QJS_OK`.
  (SandboxResult, GlobalKind) inspectGlobal(String name) {
    final n = NativeBytes(name);
    final kind = calloc<Int32>();
    try {
      final r = _run(
        (out) => golpo_qjs_inspect_global(handle, n.chars, n.length, kind, out),
      );
      return (r, GlobalKind._of(kind.value));
    } finally {
      n.free();
      calloc.free(kind);
    }
  }

  /// Runs up to [max] pending jobs; returns the result and the count run.
  (SandboxResult, int) runJobs([int max = pluginMaxJobsPerRun]) {
    final executed = calloc<Int32>();
    try {
      final r = _run(
        (out) => golpo_qjs_run_pending_jobs(handle, max, executed, out),
      );
      return (r, executed.value);
    } finally {
      calloc.free(executed);
    }
  }

  /// Settles the promise kept by [call].
  SandboxResult poll() => _run((out) => golpo_qjs_poll_result(handle, out));

  /// Defines host member [name] of [kind] (`GOLPO_QJS_HOST_ASYNC` or
  /// `GOLPO_QJS_HOST_NOTIFY`) before [installHost] (status code).
  int defineHost(String name, int kind) {
    final n = NativeBytes(name);
    try {
      return golpo_qjs_host_define(_live, n.chars, n.length, kind);
    } finally {
      n.free();
    }
  }

  /// Defines the read-only string member [name] (such as
  /// `auth.callbackUrl`) with [value] (printable ASCII, at most
  /// `GOLPO_QJS_MAX_HOST_VALUE_BYTES` bytes) before [installHost] (status
  /// code).
  int defineHostValue(String name, String value) {
    final n = NativeBytes(name);
    final v = NativeBytes(value);
    try {
      return golpo_qjs_host_define_value(
        _live,
        n.chars,
        n.length,
        v.chars,
        v.length,
      );
    } finally {
      n.free();
      v.free();
    }
  }

  /// Installs the frozen `host` global with the defined members,
  /// `host.apiVersion` ([apiVersion], the plugin's negotiated API version
  /// such as `1.0`) and `host.PluginError`; before any plugin code runs.
  SandboxResult installHost({required String apiVersion}) {
    final v = NativeBytes(apiVersion);
    try {
      return _run(
        (out) => golpo_qjs_host_install(handle, v.chars, v.length, out),
      );
    } finally {
      v.free();
    }
  }

  /// Takes the oldest queued host request, or null when there is none (or
  /// the sandbox is unusable). The arguments of a member in [nativeMembers]
  /// stay in native memory ([HostRequestRecord.nativeArgs]); the caller
  /// frees them.
  HostRequestRecord? nextHostRequest({Set<int> nativeMembers = const {}}) {
    _checkLive();
    final out = calloc<golpo_qjs_host_request>();
    try {
      if (golpo_qjs_host_next(handle, out) != GOLPO_QJS_OK) return null;
      final r = out.ref;
      if (nativeMembers.contains(r.member) && r.args_json != nullptr) {
        final args = NativeArgs._(r.args_json.cast(), r.args_len);
        // Taken over: the request's own free must not release it.
        r.args_json = nullptr;
        return HostRequestRecord(
          id: r.id,
          member: r.member,
          kind: r.kind,
          flags: r.flags,
          argsJson: '',
          nativeArgs: args,
        );
      }
      return HostRequestRecord(
        id: r.id,
        member: r.member,
        kind: r.kind,
        flags: r.flags,
        argsJson: _text(r.args_json, r.args_len) ?? '[]',
      );
    } finally {
      golpo_qjs_host_request_free(out);
      calloc.free(out);
    }
  }

  /// Async host requests not yet settled or abandoned.
  int get hostOutstanding => golpo_qjs_host_outstanding(_live);

  /// Notify entries dropped since the last read (resets the count).
  int takeDroppedNotifications() {
    final n = golpo_qjs_host_take_dropped(_live);
    return n < 0 ? 0 : n;
  }

  /// Settles taken host request [id]: resolves with the single value in the
  /// JSON array [json] when [ok], else rejects with an error built from
  /// the single object in it.
  SandboxResult settleHost(int id, {required bool ok, required String json}) {
    final j = NativeBytes(json);
    try {
      return _run(
        (out) => golpo_qjs_host_settle(
          handle,
          id,
          ok ? 1 : 0,
          j.chars,
          j.length,
          out,
        ),
      );
    } finally {
      j.free();
    }
  }

  /// Drops the kept call promise and every outstanding host request
  /// without running code (status code).
  int abandon() => golpo_qjs_abandon(_live);

  /// Frees the sandbox. Only the first successful call frees; later calls
  /// return `GOLPO_QJS_OK` without touching native memory.
  ///
  /// The state stays truthful (review of task 2.5): when the shim refuses
  /// because the sandbox is inside an entry point on another thread
  /// (`GOLPO_QJS_E_STATE`, impossible for the single owning isolate, which
  /// cannot be inside a native call while it runs this), nothing was freed,
  /// [isFreed] stays false and the finalizer stays attached as the
  /// backstop, so the sandbox is neither leaked silently nor freed twice.
  int free() {
    if (_freed) return GOLPO_QJS_OK;
    final code = golpo_qjs_sandbox_free(handle);
    if (code == GOLPO_QJS_E_STATE) return code;
    // OK, or INVALID_HANDLE (nothing left to free): either way the handle
    // is dead and the finalizer must never see it.
    _freed = true;
    _finalizer.detach(this);
    return code;
  }
}

/// The arguments of one host request, still in the native memory the shim
/// wrote them to, so that a large input never enters the heap the worker
/// shares with the UI isolate. Freed by [free]; the finalizer is the
/// backstop for a killed worker.
final class NativeArgs implements Finalizable {
  NativeArgs._(this._pointer, this._length) {
    _finalizer.attach(this, _pointer.cast(), detach: this);
  }

  // The shim allocates with the C library's malloc, whose free this is.
  static final _finalizer = NativeFinalizer(malloc.nativeFree);

  final Pointer<Uint8> _pointer;
  final int _length;
  bool _freed = false;

  /// Calls [read] with the JSON bytes, which are valid only during the call.
  T use<T>(T Function(Uint8List json) read) {
    if (_freed) throw StateError('the arguments were freed');
    return read(_pointer.asTypedList(_length));
  }

  void free() {
    if (_freed) return;
    _freed = true;
    _finalizer.detach(this);
    malloc.free(_pointer);
  }
}

/// One request taken from the sandbox's host bridge queue
/// (`golpo_qjs_host_request`).
final class HostRequestRecord {
  const HostRequestRecord({
    required this.id,
    required this.member,
    required this.kind,
    required this.flags,
    required this.argsJson,
    this.nativeArgs,
  });

  /// Chosen by the shim; unique per sandbox, increasing from 1.
  final int id;

  /// Index of the member in definition order.
  final int member;

  /// `GOLPO_QJS_HOST_ASYNC` or `GOLPO_QJS_HOST_NOTIFY`.
  final int kind;

  /// `GOLPO_QJS_HOST_FLAG_*` of a notify entry.
  final int flags;

  /// The arguments as a JSON array, serialised by the structural
  /// serializer. Empty when they are in [nativeArgs].
  final String argsJson;

  /// The same arguments left in native memory, for the members the caller
  /// of [QuickJsSandbox.nextHostRequest] named.
  final NativeArgs? nativeArgs;
}
