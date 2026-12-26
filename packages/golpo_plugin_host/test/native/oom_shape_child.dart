/// The child process of `oom_shape_finding_test.dart`: fills a heap of the
/// size that crashed the process with the properties of one object. Prints
/// `RESULT <code>` when it survives; with the open finding it dies instead.
library;

import 'dart:io';

import 'package:golpo_plugin_host/src/runtime/quickjs_sandbox.dart';

const _program = '''
function search(q) {
  var big = {};
  for (var i = 0; i < 200000; i++) big["k" + i] = i;
  return big;
}
''';

void main(List<String> args) {
  final heap = int.parse(args.isEmpty ? '1896448' : args.first);
  final sb = QuickJsSandbox.create(
    memoryLimit: heap,
    maxStackSize: 256 << 10,
    cpuBudget: const Duration(seconds: 5),
  );
  sb.eval(_program);
  final r = sb.call('search');
  stdout.writeln('RESULT ${r.code} fault=${sb.fault}');
  sb.free();
}
