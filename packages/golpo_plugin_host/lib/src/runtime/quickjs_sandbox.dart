/// A small, safe Dart owner of one shim sandbox (one QuickJS runtime and
/// context, `native/golpo_qjs.h`).
///
/// Used only inside a plugin's worker isolate (`plugin_worker.dart`): the
/// native handle never leaves the isolate that created it. The sandbox is
/// freed exactly once, by [QuickJsSandbox.free]; a [NativeFinalizer] frees it
/// as a backstop if the owner is dropped without freeing (for example when
/// the worker isolate dies).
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
  (SandboxResult, int) runJobs([int max = 1 << 20]) {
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

  /// Frees the sandbox. Only the first call frees; later calls return
  /// `GOLPO_QJS_OK` without touching native memory.
  int free() {
    if (_freed) return GOLPO_QJS_OK;
    _freed = true;
    _finalizer.detach(this);
    return golpo_qjs_sandbox_free(handle);
  }
}
