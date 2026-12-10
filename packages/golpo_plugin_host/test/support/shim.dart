/// Test-only convenience over the production sandbox wrapper
/// (`lib/src/runtime/quickjs_sandbox.dart`): string arguments, a short
/// default heap and budget, and [callAndSettle], so the shim tests stay
/// readable.
library;

import 'dart:ffi';
import 'dart:io';

import 'package:golpo_plugin_host/src/native/quickjs_bindings.dart';
import 'package:golpo_plugin_host/src/runtime/quickjs_sandbox.dart';

export 'package:golpo_plugin_host/src/runtime/quickjs_sandbox.dart'
    show NativeBytes;

/// Outcome of one shim entry point.
typedef ShimResult = SandboxResult;

/// One sandbox (QuickJS runtime + context) driven synchronously.
class Sandbox {
  Sandbox._(this._sandbox, this.cancelFlag);

  /// Creates a sandbox; [cancelFlag] may be shared with another isolate.
  factory Sandbox({
    int memoryLimit = 32 << 20,
    int maxStackSize = 512 << 10,
    Pointer<Int32>? cancelFlag,
    Duration budget = const Duration(seconds: 5),
  }) {
    final QuickJsSandbox s;
    try {
      s = QuickJsSandbox.create(
        memoryLimit: memoryLimit,
        maxStackSize: maxStackSize,
        cancelFlag: cancelFlag,
        cpuBudget: budget,
      );
    } on SandboxCreateException {
      throw StateError('golpo_qjs_sandbox_new failed');
    }
    return Sandbox._(s, cancelFlag);
  }

  final QuickJsSandbox _sandbox;
  final Pointer<Int32>? cancelFlag;

  Pointer<golpo_qjs_sandbox> get handle => _sandbox.handle;

  int setBudget(Duration budget) => _sandbox.setBudget(budget);

  Duration get cpuUsed => _sandbox.cpuUsed;

  int get fault => _sandbox.fault;

  /// Evaluates [source] as a classic script.
  ShimResult eval(
    String source, {
    String file = 'test.js',
    bool strict = true,
  }) => _sandbox.eval(source, file: file, strict: strict);

  /// Calls the global function [name] with a JSON array of arguments.
  ShimResult call(String name, [String argsJson = '[]']) =>
      _sandbox.call(name, argsJson);

  /// Runs up to [max] pending jobs; returns the result and the count run.
  (ShimResult, int) runJobs([int max = 1 << 20]) => _sandbox.runJobs(max);

  ShimResult poll() => _sandbox.poll();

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

  int free() => _sandbox.free();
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
