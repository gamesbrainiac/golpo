/// A full heap ends in the memory-limit fault, never in a dead process
/// (task 1.25, found by the shim fuzz test, PLG-215, seed 3364).
///
/// The vendored quickjs-ng crashed with a segmentation fault when the shim's
/// allocator refused a request inside the growth of one object's property
/// table: `resize_properties` took the shape off the collector's list, then
/// called `js_realloc`, which raises the out-of-memory error (an object, so
/// the collector can run) before it returns. Local patch
/// `tools/quickjs/patches/0002-oom-shape-gc-list.patch` relinks the shape
/// first. Which allocation is the refused one depends on the heap limit, so a
/// child process (a crash would end this test run) fills heaps from 1 to 8
/// MiB, in steps, with three programs, and every run must end with
/// `E_MEMORY` and a sticky memory fault. The exact limit that crashed the
/// engine, 1,896,448 bytes, is one of them.
@Timeout(Duration(seconds: 240))
library;

import 'dart:io';

import 'package:golpo_plugin_host/src/native/quickjs_bindings.dart';
import 'package:test/test.dart';

import '../support/native_child.dart';

/// The package folder, whether the tests run from it or from the repository
/// root (as `tools/test.sh` does).
Directory get _packageDir {
  for (final d in [
    Directory.current,
    Directory('packages/golpo_plugin_host'),
  ]) {
    if (File('${d.path}/test/native/oom_shape_child.dart').existsSync()) {
      return d;
    }
  }
  throw StateError('package folder not found from ${Directory.current}');
}

/// The repository root.
Directory get _repoRoot {
  for (final d in [Directory('../..'), Directory.current]) {
    if (File('${d.path}/tools/quickjs/update.sh').existsSync()) return d;
  }
  throw StateError('repository root not found from ${Directory.current}');
}

/// The child, built once for all its runs.
late String _program;

Future<List<List<String>>> _sweep(int from, int to, int step) async {
  final r = await Process.run(_program, ['$from', '$to', '$step']);
  final out = '${r.stdout}${r.stderr}';
  expect(r.exitCode, 0, reason: 'the engine process died:\n$out');
  expect(out, isNot(contains('CRASH')), reason: out);
  return [
    for (final l in out.split('\n'))
      if (l.startsWith('RESULT ')) l.split(' '),
  ];
}

void main() {
  setUpAll(() async {
    _program = await buildNativeChild(
      _packageDir,
      'test/native/oom_shape_child.dart',
    );
  });

  test(
    'the heap limit that crashed the engine ends in a memory fault',
    () async {
      final rows = await _sweep(1896448, 1896448, 1);
      expect(rows, hasLength(3));
      for (final row in rows) {
        expect(row[3], '$GOLPO_QJS_E_MEMORY', reason: row.join(' '));
        expect(row[4], 'fault=$GOLPO_QJS_E_MEMORY', reason: row.join(' '));
      }
    },
  );

  test('heap limits from 1 to 8 MiB all end in memory faults', () async {
    final rows = await _sweep(1 << 20, 8 << 20, 24 * 1024 + 8);
    expect(rows.length, greaterThan(3 * 250));
    for (final row in rows) {
      expect(row[3], '$GOLPO_QJS_E_MEMORY', reason: row.join(' '));
      expect(row[4], 'fault=$GOLPO_QJS_E_MEMORY', reason: row.join(' '));
    }
  });

  test('the patch is applied to the vendored sources', () {
    // Later patches may touch the same lines, so the script takes them off
    // one after the other.
    final r = Process.runSync('bash', [
      'tools/quickjs/check-patches.sh',
    ], workingDirectory: _repoRoot.path);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
  });
}
