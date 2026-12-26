/// The child process of `oom_shape_test.dart`: for every heap limit of a
/// range it fills the heap with the properties of objects (three programs)
/// and prints `RESULT <program> <heap> <code> fault=<fault>`. A crash of the
/// engine ends this process instead, which the test notices.
library;

import 'dart:io';

import 'package:golpo_plugin_host/src/runtime/quickjs_sandbox.dart';

const _programs = <String>[
  // The program that crashed the engine at 1,896,448 bytes.
  'function search(q){var big={};for(var i=0;i<200000;i++)big["k"+i]=i;return big;}',
  // Integer keys and a second object growing alongside.
  'function search(q){var a={},b={};for(var i=0;i<400000;i++){a[i*7]=i;b["x"+i]=a;}return a;}',
  // Many objects, each with a growing table, kept alive.
  'function search(q){var all=[];for(var n=0;;n++){var o={};for(var j=0;j<40;j++)o["p"+j]=j;all.push(o);}}',
];

void main(List<String> args) {
  final from = int.parse(args[0]);
  final to = int.parse(args[1]);
  final step = int.parse(args[2]);
  for (var p = 0; p < _programs.length; p++) {
    for (var heap = from; heap <= to; heap += step) {
      final sb = QuickJsSandbox.create(
        memoryLimit: heap,
        maxStackSize: 256 << 10,
        cpuBudget: const Duration(seconds: 20),
      );
      sb.eval(_programs[p]);
      sb.setBudget(const Duration(seconds: 20));
      final r = sb.call('search');
      stdout.writeln('RESULT $p $heap ${r.code} fault=${sb.fault}');
      sb.free();
    }
  }
}
