/// Test-only convenience over the generated shim bindings
/// (`lib/src/native/quickjs_bindings.dart`). The real runtime wrapper with
/// policy (worker isolates, watchdog) is task 2.5 and later; this only
/// marshals strings and results so the shim tests stay readable.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:golpo_plugin_host/src/native/quickjs_bindings.dart';

/// Outcome of one shim entry point.
class ShimResult {
  ShimResult(
    this.code,
    this.json,
    this.name,
    this.message,
    this.stack, {
    this.reason = GOLPO_QJS_REASON_NONE,
    this.detail = GOLPO_QJS_DETAIL_NONE,
    this.path,
  });

  final int code;

  /// JSON text of the value on [GOLPO_QJS_OK]; null when it has no JSON form.
  final String? json;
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
      'ShimResult(code: $code, json: $json, name: $name, '
      'message: $message, stack: $stack, reason: $reason, detail: $detail, '
      'path: $path)';
}

String? _text(Pointer<Char> p, int len) => p == nullptr
    ? null
    : utf8.decode(p.cast<Uint8>().asTypedList(len), allowMalformed: true);

/// UTF-8 bytes in native memory (no terminating NUL), freed by [free].
class NativeBytes {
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

/// One sandbox (QuickJS runtime + context) driven synchronously.
class Sandbox {
  Sandbox._(this.handle, this.cancelFlag);

  /// Creates a sandbox; [cancelFlag] may be shared with another isolate.
  factory Sandbox({
    int memoryLimit = 32 << 20,
    int maxStackSize = 512 << 10,
    Pointer<Int32>? cancelFlag,
    Duration budget = const Duration(seconds: 5),
  }) {
    final h = golpo_qjs_sandbox_new(
      memoryLimit,
      maxStackSize,
      cancelFlag ?? nullptr,
    );
    if (h == nullptr) throw StateError('golpo_qjs_sandbox_new failed');
    final s = Sandbox._(h, cancelFlag);
    s.setBudget(budget);
    return s;
  }

  final Pointer<golpo_qjs_sandbox> handle;
  final Pointer<Int32>? cancelFlag;
  bool _freed = false;

  int setBudget(Duration budget) =>
      golpo_qjs_set_cpu_budget(handle, budget.inMicroseconds);

  Duration get cpuUsed => Duration(microseconds: golpo_qjs_cpu_used_us(handle));

  int get fault => golpo_qjs_sandbox_fault(handle);

  ShimResult _run(int Function(Pointer<golpo_qjs_result>) entry) {
    final out = calloc<golpo_qjs_result>();
    try {
      final code = entry(out);
      final r = out.ref;
      if (r.code != code) {
        throw StateError('result code ${r.code} != returned $code');
      }
      return ShimResult(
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

  /// Evaluates [source] as a classic script.
  ShimResult eval(
    String source, {
    String file = 'test.js',
    bool strict = true,
  }) {
    final src = NativeBytes(source);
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

  /// Calls the global function [name] with a JSON array of arguments.
  ShimResult call(String name, [String argsJson = '[]']) {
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

  /// Runs up to [max] pending jobs; returns the result and the count run.
  (ShimResult, int) runJobs([int max = 1 << 20]) {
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

  ShimResult poll() => _run((out) => golpo_qjs_poll_result(handle, out));

  /// Calls [name] and, when it returns a pending promise, pumps jobs and
  /// polls until it settles (or the queue runs dry or a fault happens).
  ShimResult callAndSettle(String name, [String argsJson = '[]']) {
    var r = call(name, argsJson);
    while (r.code == GOLPO_QJS_PENDING) {
      final (jobs, executed) = runJobs();
      if (jobs.code != GOLPO_QJS_OK) return jobs;
      r = poll();
      if (r.code == GOLPO_QJS_PENDING && executed == 0) return r;
    }
    return r;
  }

  int free() {
    if (_freed) return GOLPO_QJS_OK;
    _freed = true;
    return golpo_qjs_sandbox_free(handle);
  }
}

/// Reads a hostile fixture and turns its ES module `export` declarations
/// into script declarations: the shim evaluates classic scripts only, whose
/// top-level functions are global properties (how bundles expose entry
/// points is decided by the runtime wrapper, task 2.5).
String hostileFixture(String file) {
  final dir = [
    'test/fixtures/hostile',
    'packages/golpo_plugin_host/test/fixtures/hostile',
  ].map(Directory.new).firstWhere((d) => d.existsSync());
  final text = File('${dir.path}/$file').readAsStringSync();
  return text.replaceAll(RegExp(r'^export ', multiLine: true), '');
}
