/// Runs the shared sandbox vectors (`tools/plugin-fixtures/vectors/
/// sandbox-results.json`, task REF-111 of add-reference-plugins) through the
/// native shim. The plugin SDK runs the same file through its harness
/// engine, the same shim compiled to WebAssembly
/// (`packages/plugin_sdk/test/harness-engine.test.ts`), so the app and the
/// harness give the same outcome for every case. The file's staleness is
/// checked with the other vector files (`test/install/vectors_test.dart`).
library;

import 'dart:convert';
import 'dart:io';

import 'package:golpo_plugin_host/golpo_plugin_host.dart'
    show maxPluginValueBytes, maxPluginValueDepth, maxPluginValueItems;
import 'package:golpo_plugin_host/src/native/quickjs_bindings.dart';
import 'package:golpo_plugin_host/src/runtime/quickjs_sandbox.dart';
import 'package:test/test.dart';

/// Status, reason and detail names of the vectors (golpo_qjs.h without the
/// GOLPO_QJS_ prefix).
const _codes = {
  'OK': GOLPO_QJS_OK,
  'PENDING': GOLPO_QJS_PENDING,
  'E_EXCEPTION': GOLPO_QJS_E_EXCEPTION,
  'E_CANCELLED': GOLPO_QJS_E_CANCELLED,
  'E_CPU_BUDGET': GOLPO_QJS_E_CPU_BUDGET,
  'E_MEMORY': GOLPO_QJS_E_MEMORY,
  'E_STACK': GOLPO_QJS_E_STACK,
  'E_FAULTED': GOLPO_QJS_E_FAULTED,
  'E_INVALID_ARGUMENT': GOLPO_QJS_E_INVALID_ARGUMENT,
  'E_NOT_FOUND': GOLPO_QJS_E_NOT_FOUND,
  'E_REJECTED': GOLPO_QJS_E_REJECTED,
};
const _reasons = {
  'NONE': GOLPO_QJS_REASON_NONE,
  'ACCESSOR': GOLPO_QJS_REASON_ACCESSOR,
  'PROXY': GOLPO_QJS_REASON_PROXY,
  'UNSUPPORTED_TYPE': GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
  'CYCLE': GOLPO_QJS_REASON_CYCLE,
  'TOO_DEEP': GOLPO_QJS_REASON_TOO_DEEP,
  'TOO_MANY_ITEMS': GOLPO_QJS_REASON_TOO_MANY_ITEMS,
  'TOO_LARGE': GOLPO_QJS_REASON_TOO_LARGE,
  'INVALID_STRING': GOLPO_QJS_REASON_INVALID_STRING,
  'MALFORMED_JSON': GOLPO_QJS_REASON_MALFORMED_JSON,
  'DUPLICATE_KEY': GOLPO_QJS_REASON_DUPLICATE_KEY,
};
const _details = {
  'NONE': GOLPO_QJS_DETAIL_NONE,
  'UNDEFINED': GOLPO_QJS_DETAIL_UNDEFINED,
  'FUNCTION': GOLPO_QJS_DETAIL_FUNCTION,
  'SYMBOL': GOLPO_QJS_DETAIL_SYMBOL,
  'SYMBOL_KEY': GOLPO_QJS_DETAIL_SYMBOL_KEY,
  'BIGINT': GOLPO_QJS_DETAIL_BIGINT,
  'NON_FINITE': GOLPO_QJS_DETAIL_NON_FINITE,
  'ARRAY_HOLE': GOLPO_QJS_DETAIL_ARRAY_HOLE,
  'EXOTIC': GOLPO_QJS_DETAIL_EXOTIC,
  'PROTOTYPE': GOLPO_QJS_DETAIL_PROTOTYPE,
  'UNLISTABLE': GOLPO_QJS_DETAIL_UNLISTABLE,
};

Directory _vectorsDir() {
  var dir = Directory.current.absolute;
  while (true) {
    final candidate = Directory('${dir.path}/tools/plugin-fixtures/vectors');
    if (candidate.existsSync()) return candidate;
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError('tools/plugin-fixtures/vectors not found');
    }
    dir = parent;
  }
}

/// Runs one case as `vectors/README.md` ("sandbox-results.json") says.
(SandboxResult, int) _run(
  Map<String, Object?> sandbox,
  String apiVersion,
  Map<String, Object?> c,
) {
  final sb = QuickJsSandbox.create(
    memoryLimit: sandbox['memoryBytes']! as int,
    maxStackSize: sandbox['stackBytes']! as int,
    cpuBudget: Duration(milliseconds: sandbox['cpuBudgetMs']! as int),
  );
  try {
    final installed = sb.installHost(apiVersion: apiVersion);
    expect(installed.code, GOLPO_QJS_OK, reason: '$installed');
    final evaluated = sb.eval(c['script']! as String, file: 'bundle.js');
    expect(
      evaluated.code,
      anyOf(GOLPO_QJS_OK, GOLPO_QJS_E_REJECTED),
      reason: 'the script must load: $evaluated',
    );
    var r = sb.call('result', (c['argsJson'] as String?) ?? '[]');
    while (r.code == GOLPO_QJS_PENDING) {
      final (jobs, executed) = sb.runJobs();
      if (jobs.code != GOLPO_QJS_OK) {
        r = jobs;
        break;
      }
      r = sb.poll();
      if (r.code == GOLPO_QJS_PENDING && executed == 0) break;
    }
    return (r, sb.fault);
  } finally {
    sb.free();
  }
}

void main() {
  final doc = jsonDecode(
    File('${_vectorsDir().path}/sandbox-results.json').readAsStringSync(),
  ) as Map<String, Object?>;
  final sandbox = doc['sandbox']! as Map<String, Object?>;
  final apiVersion = doc['apiVersion']! as String;
  final cases = (doc['cases']! as List<Object?>).cast<Map<String, Object?>>();

  test('the header records the value limits of policy.dart', () {
    expect(doc['limits'], {
      'maxPluginValueBytes': maxPluginValueBytes,
      'maxPluginValueDepth': maxPluginValueDepth,
      'maxPluginValueItems': maxPluginValueItems,
    });
  });

  test('a fresh sandbox has exactly the global surface of the vectors', () {
    final surface = doc['globalSurface']! as Map<String, Object?>;
    final sb = QuickJsSandbox.create(memoryLimit: 32 << 20);
    addTearDown(sb.free);
    final names = sb.eval('Reflect.ownKeys(globalThis).map(String).sort()');
    expect(
      names.value,
      [...(surface['ownKeys']! as List<Object?>), 'Symbol(Symbol.toStringTag)']
        ..sort((a, b) => (a! as String).compareTo(b! as String)),
    );
    for (final name in (surface['forbidden']! as List<Object?>)) {
      final r = sb.eval("typeof globalThis['$name']");
      expect(r.value, 'undefined', reason: '$name');
    }
  });

  group('sandbox-results.json', () {
    for (final c in cases) {
      test('${c['name']}: ${c['description']}', () {
        final e = c['expected']! as Map<String, Object?>;
        final (r, fault) = _run(sandbox, apiVersion, c);
        expect(r.code, _codes[e['code']], reason: '$r');
        if (e.containsKey('json')) expect(r.json, e['json'], reason: '$r');
        if (e['reason'] case final String reason) {
          expect(r.reason, _reasons[reason], reason: '$r');
        }
        if (e['detail'] case final String detail) {
          expect(r.detail, _details[detail], reason: '$r');
        }
        if (e.containsKey('path')) expect(r.path, e['path'], reason: '$r');
        if (e['name'] case final String name) expect(r.name, name);
        if (e['message'] case final String message) {
          expect(r.message, message);
        }
        if (e['fault'] case final String f) expect(fault, _codes[f]);
      });
    }
  });
}
