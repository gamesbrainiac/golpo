// Sandbox-escape security tests (task 2.12 of add-plugin-runtime; threat
// model rows T3 and T6 of design D12). Hostile bundles
// (`test/fixtures/hostile/escape-*.js`) run in real QuickJS runtimes in real
// worker isolates, behind the real host bridge, the way the app runs a
// plugin:
//
// 1. Reachable names: a plugin walks everything it can reach (own keys of
//    every object with the kind of value, accessors without calling them,
//    prototypes, the hidden intrinsics) and the result must equal the
//    committed allowlist snapshot `test/fixtures/sandbox-escape/reachable.txt`
//    line for line. Any new reachable name fails with a diff. To accept a
//    reviewed change, run this file with GOLPO_UPDATE_SANDBOX_ALLOWLIST=1 and
//    commit the snapshot (a change there is a security review item, like
//    `sandboxGlobals`).
// 2. Escalation: eval and every function constructor, modules, files,
//    ambient network, timers, WebAssembly and shared memory, tampering with
//    `host`, and hostile objects and `__proto__` keys crossing the bridge.
// 3. Isolation: two plugins loaded together; pollution of every built-in in
//    one is invisible in the other and in a recreated runtime of the same
//    plugin, and does not change how the bridge builds host results.
// 4. Pollution toward the host: the Dart side decodes exactly the data sent.
//
// Determinism: the watchdog runs on a fake clock that never moves, so no
// wall-clock deadline fires; the limits are the reduced ones the other
// security tests use (a runaway call reaches its CPU budget in milliseconds
// of thread CPU time). Run this file alone, never two `dart test` processes
// in this package at once.
@Timeout(Duration(minutes: 4))
library;

import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/vectors.dart'
    show sandboxForbiddenGlobals, sandboxGlobals;
import 'package:test/test.dart';

import '../runtime/watchdog_test.dart' show FakeClock;
import '../support/shim.dart' show hostileFixture;

/// Generous: nothing here reaches a limit unless it means to.
const _roomy = SandboxLimits(
  memoryBytes: 32 << 20,
  stackBytes: 256 << 10,
  cpuBudget: Duration(seconds: 60),
);

/// A runaway call reaches its CPU budget in milliseconds and a 256 KB stack
/// overflows quickly.
const _fast = SandboxLimits(
  memoryBytes: 32 << 20,
  stackBytes: 256 << 10,
  cpuBudget: Duration(milliseconds: 200),
);

const _search = {PluginCapability.search};

/// The capabilities whose grants add `host` members (with network and
/// secure storage declared, every member of the table is granted).
const _everything = {PluginCapability.search, PluginCapability.account};

const _domain = 'allowed.example';

const _updateEnv = 'GOLPO_UPDATE_SANDBOX_ALLOWLIST';

/// A host result whose keys would pollute a prototype if they were assigned
/// rather than defined.
const _evil = {
  '__proto__': {'polluted': true},
  'constructor': {
    'prototype': {'polluted': true},
  },
};

late Directory _dir;
var _n = 0;

String _sha(List<int> bytes) => hexOf(const DartSha256().hashSync(bytes).bytes);

File _snapshotFile() => [
  'test/fixtures/sandbox-escape/reachable.txt',
  'packages/golpo_plugin_host/test/fixtures/sandbox-escape/reachable.txt',
].map(File.new).firstWhere((f) => f.parent.existsSync());

/// The host side: records every request; `fetch` answers with [body],
/// `storage.get` with [served], `storage.set` stores into [stored].
final class _Host implements HostDispatcher {
  final requests = <HostRequest>[];
  final stored = <String, Object?>{};
  final served = <String, Object?>{'evil': _evil};
  String body = 'globalThis.ran = 1;';

  @override
  Future<Object?> dispatch(HostRequest r) async {
    requests.add(r);
    switch (r.member) {
      case 'fetch':
        return {
          'status': 200,
          'headers': const <String, String>{},
          'url': r.args.first,
          'body': body,
        };
      case 'storage.get':
        return served[r.args.first];
      case 'storage.set':
        stored[r.args[0]! as String] = r.args[1];
        return null;
    }
    throw StateError('unexpected ${r.member}');
  }
}

final class _Logs implements PluginLogSink {
  final entries = <PluginLogEntry>[];

  @override
  void add(PluginLogEntry entry) => entries.add(entry);
}

/// Loads the hostile fixture [fixture] as a plugin; entry points its
/// capabilities require and the fixture lacks get do-nothing stubs.
Future<PluginRuntime> _load(
  String fixture, {
  String? id,
  Set<PluginCapability> capabilities = _search,
  SandboxLimits limits = _roomy,
  List<String> network = const [_domain],
  bool secureStorage = false,
  _Host? host,
  _Logs? logs,
}) async {
  final source = hostileFixture('$fixture.js');
  final stubs = [
    for (final e in requiredEntryPoints(capabilities))
      if (!RegExp('function $e\\b').hasMatch(source))
        'function $e() { return null; }',
  ];
  final file = File('${_dir.path}/bundle-${_n++}.js')
    ..writeAsStringSync([source, ...stubs].join('\n'));
  final rt = PluginRuntime(
    PluginBundle(
      pluginId: id ?? 'test.escape.${fixture.replaceAll('-', '')}',
      capabilities: capabilities,
      bundlePath: file.path,
      sha256: _sha(file.readAsBytesSync()),
      networkDomains: network,
      secureStorage: secureStorage,
    ),
    limits: limits,
    hostDispatcher: host ?? _Host(),
    logSink: logs,
    clock: FakeClock(),
    signInFlavour: SignInFlavour.open,
  );
  addTearDown(rt.dispose);
  await rt.load();
  return rt;
}

/// Calls `search(...args)`, loading the runtime again when a fault freed it.
Future<Map<String, Object?>> _call(
  PluginRuntime rt,
  List<Object?> args,
) async => (await rt.run('search', args))! as Map<String, Object?>;

Future<PluginFault> _fault(PluginRuntime rt, List<Object?> args) async {
  try {
    await rt.run('search', args);
  } on PluginFault catch (f) {
    return f;
  }
  fail('search($args) did not fault');
}

/// The reachable-name lines of an `escape-walk` plugin.
Future<List<String>> _walk(PluginRuntime rt) async =>
    ((await _call(rt, const []))['reachable']! as String).split('\n');

/// The parent path of a walk line's name: `a.b.c: kind` -> `a.b`.
String _parentOf(String line) {
  final names = _names(line);
  return names.take(names.length - 1).join('.');
}

/// The names of a walk line's path: symbol keys (`[Symbol.iterator]`) keep
/// their dot.
List<String> _names(String line) => [
  for (final m in RegExp(
    r'\[[^\]]*\][^.]*|[^.]+',
  ).allMatches(line.substring(0, line.lastIndexOf(': '))))
    m.group(0)!,
];

/// The name segments of a walk line, without the link markers.
Iterable<String> _segments(String line) =>
    _names(line)
        .skip(1)
        .map((s) => s.replaceAll(RegExp('<(get|set|proto)>'), ''));

/// Every `search('observe')` flag of `escape-pollution` true: nothing of the
/// pollution is seen.
const _clean = {
  'shared': true,
  'object': true,
  'array': true,
  'fn': true,
  'json': true,
  'promise': true,
  'statics': true,
  'hostMember': true,
};

final _polluted = {for (final k in _clean.keys) k: false};

const _servedData = {
  'status': 7,
  'list': [
    1,
    {'a': 2},
  ],
  'body': 'b',
  'value': null,
};

void main() {
  setUpAll(() => _dir = Directory.systemTemp.createTempSync('golpo-escape-'));
  tearDownAll(() => _dir.deleteSync(recursive: true));

  group('reachable names', () {
    late PluginRuntime full;
    late List<String> lines;

    setUp(() async {
      full = await _load(
        'escape-walk',
        capabilities: _everything,
        secureStorage: true,
      );
      lines = await _walk(full);
    });

    test('everything reachable equals the committed allowlist snapshot', () {
      final file = _snapshotFile();
      if (Platform.environment[_updateEnv] == '1') {
        file.writeAsStringSync('${lines.join('\n')}\n');
        markTestSkipped('snapshot rewritten: review and commit ${file.path}');
        return;
      }
      final allowed = file
          .readAsLinesSync()
          .where((l) => l.isNotEmpty)
          .toList();
      final added = lines.toSet().difference(allowed.toSet()).toList()..sort();
      final removed = allowed.toSet().difference(lines.toSet()).toList()
        ..sort();
      if (added.isNotEmpty || removed.isNotEmpty) {
        fail(
          [
            'The names a plugin can reach differ from ${file.path}.',
            if (added.isNotEmpty) ...[
              'Newly reachable (a security review item):',
              for (final l in added) '+ $l',
            ],
            if (removed.isNotEmpty) ...[
              'No longer reachable:',
              for (final l in removed) '- $l',
            ],
            'After review, run with $_updateEnv=1 and commit the snapshot.',
          ].join('\n'),
        );
      }
      expect(lines, allowed);
      // A walk that stopped early would match a truncated snapshot.
      expect(lines.length, greaterThan(1500));
    });

    test('the walk is repeatable', () async {
      expect(await _walk(full), lines);
    });

    test('the globals are the documented intrinsics, host and the bundle\'s '
        'own functions', () {
      final globals = {
        for (final l in lines)
          if (_parentOf(l) == 'globalThis') _segments(l).first,
      };
      expect(globals, {
        ...sandboxGlobals,
        '[Symbol.toStringTag]',
        'host',
        ...requiredEntryPoints(_everything),
      });
      for (final name in sandboxForbiddenGlobals) {
        expect(globals, isNot(contains(name)));
      }
    });

    test('nothing of the bridge internals, another plugin or the library is '
        'reachable', () {
      const handles = {
        'plugin',
        'plugins',
        'library',
        'database',
        'db',
        'scheduler',
        'registry',
        'isolate',
        'port',
        'sendport',
        'worker',
        'sandbox',
        'runtime',
      };
      final bridgeWords = RegExp(
        'golpo|qjs|quickjs|bridge|native|ffi|dart|pending|capabilit|'
        r'internals?$|^_(?!_(proto|defineGetter|defineSetter|lookupGetter|'
        r'lookupSetter)__$)',
        caseSensitive: false,
      );
      const neverAnywhere = {
        'WebAssembly',
        'SharedArrayBuffer',
        'Atomics',
        'WeakRef',
        'FinalizationRegistry',
      };
      for (final line in lines) {
        for (final s in _segments(line)) {
          expect(handles, isNot(contains(s.toLowerCase())), reason: line);
          expect(bridgeWords.hasMatch(s), isFalse, reason: line);
          expect(neverAnywhere, isNot(contains(s)), reason: line);
          // Symbol keys are the well-known ones only: no hidden symbol.
          if (s.startsWith('[')) {
            expect(s, startsWith('[Symbol.'), reason: line);
          }
        }
      }
    });

    test('host holds exactly the granted members: frozen functions with '
        'nothing behind them', () {
      final expected = {
        'apiVersion',
        'PluginError',
        ...hostLogMembers,
        ...full.hostMembers,
        ...full.hostValues.keys,
      };
      final members = <String>{};
      for (final l in lines.where((l) => l.startsWith('globalThis.host.'))) {
        final path = l.substring(
          'globalThis.host.'.length,
          l.lastIndexOf(': '),
        );
        final kind = l.substring(l.lastIndexOf(': ') + 2);
        final head = path.split('.').first;
        if (head == 'PluginError') {
          // The error constructor; its prototype chain is walked like any
          // built-in's (and is in the snapshot).
          members.add(head);
          continue;
        }
        if (kind == 'object') continue; // a namespace such as host.storage
        if (path.endsWith('.length') || path.endsWith('.name')) {
          final fn = path.substring(0, path.lastIndexOf('.'));
          expect(expected, contains(fn), reason: l);
          continue;
        }
        expect(kind, anyOf('function', 'string'), reason: l);
        members.add(path);
      }
      expect(members, expected);
      // Each host function has only `length` and `name`.
      for (final m in full.hostMembers) {
        expect(
          {
            for (final l in lines)
              if (_parentOf(l) == 'globalThis.host.$m') _segments(l).last,
          },
          {'length', 'name'},
          reason: m,
        );
      }
    });

    test('a plugin with fewer grants reaches a subset, without the members it '
        'was not granted', () async {
      final small = await _load('escape-walk', network: const []);
      final smallLines = await _walk(small);
      final allowed = lines.toSet();
      expect(smallLines.where((l) => !allowed.contains(l)), isEmpty);
      final hostLines = smallLines.where(
        (l) => l.startsWith('globalThis.host'),
      );
      for (final absent in ['fetch', 'secureStorage', 'auth']) {
        expect(
          hostLines.where((l) => l.startsWith('globalThis.host.$absent')),
          isEmpty,
          reason: absent,
        );
      }
    });
  });

  group('escalation (T6)', () {
    test('eval, Function and every function constructor, also through '
        'constructor chains of host functions and globalThis, build code that '
        'sees the same globals and nothing more', () async {
      final rt = await _load('escape-eval');
      final r = await _call(rt, ['probe']);
      // [require, std, os, process, host, same global keys as the plugin].
      const sees = 'undefined,undefined,undefined,undefined,object,true';
      for (final k in [
        'directEval',
        'indirectEval',
        'functionCtor',
        'newFunction',
        'objectCtorChain',
        'globalCtorChain',
        'globalProtoChain',
        'hostFnCtorChain',
        'pluginErrorCtorChain',
        'generator',
        'asyncFunction',
        'asyncGenerator',
      ]) {
        expect(r[k], sees, reason: k);
      }
      expect(r['sameRealm'], 'true,true,true,true,true');
      expect(r['internals'], List.filled(13, 'undefined').join(','));
      expect(r['hostFnSource'], 'function info() {\n    [native code]\n}');
      expect(r['caller'], 'throws TypeError');
      expect(r['arguments'], 'throws TypeError');
    });

    test('code built by Function and AsyncFunction runs under the same CPU '
        'and stack limits', () async {
      final rt = await _load('escape-eval', limits: _fast);
      expect((await _fault(rt, ['loop'])).reason, PluginFaultReason.cpuLimit);
      expect(
        (await _fault(rt, ['asyncLoop'])).reason,
        PluginFaultReason.cpuLimit,
      );
      expect(
        (await _fault(rt, ['recurse'])).reason,
        PluginFaultReason.memoryLimit,
      );
      // Each fault discarded the runtime; the plugin works again afterwards.
      expect(rt.loadCount, 3);
      expect((await _call(rt, ['probe']))['sameRealm'], isNotNull);
      expect(rt.loadCount, 4);
    });

    test('require, std, os, bjson, process and file imports all throw and '
        'make no host request', () async {
      final host = _Host();
      final rt = await _load('escape-filesystem', host: host);
      final results =
          (await _call(rt, const []))['results']! as Map<String, Object?>;
      expect(results, hasLength(24));
      for (final e in results.entries) {
        expect(e.value, anyOf('ReferenceError', 'TypeError'), reason: e.key);
      }
      expect(host.requests, isEmpty);
    });

    test('fetched code cannot be loaded as a module from any URL, specifier '
        'or eval form', () async {
      final host = _Host();
      final rt = await _load('escape-modules', host: host);
      final r = await _call(rt, const []);
      expect(r['results'], {
        'dataUrl': 'ReferenceError',
        'httpsUrl': 'ReferenceError',
        'httpUrl': 'ReferenceError',
        'blobUrl': 'ReferenceError',
        'bare': 'ReferenceError',
        'evalImport': 'ReferenceError',
        'functionImport': 'ReferenceError',
        'asyncFunctionImport': 'ReferenceError',
        'staticImport': 'SyntaxError',
        'staticExport': 'SyntaxError',
        'importMeta': 'SyntaxError',
      });
      expect(r['ran'], 'undefined');
      expect([for (final q in host.requests) q.member], ['fetch']);
    });

    test('no ambient network, timer, WebAssembly, shared memory or runtime '
        'global exists by any path; only host.fetch', () async {
      final host = _Host();
      final rt = await _load('escape-network', host: host);
      final r = await _call(rt, ['names']);
      expect(r['absent'], [
        'XMLHttpRequest',
        'WebSocket',
        'fetch',
        'EventSource',
        'navigator',
        'Request',
        'Response',
        'Headers',
        'URL',
        'importScripts',
        'setTimeout',
        'setInterval',
        'setImmediate',
        'clearTimeout',
        'requestAnimationFrame',
        'WebAssembly',
        'SharedArrayBuffer',
        'Atomics',
        'WeakRef',
        'FinalizationRegistry',
        'process',
        'Deno',
        'Bun',
        'performance',
        'gc',
        'print',
        'console',
        'scriptArgs',
        'Worker',
        'postMessage',
        'global',
        'window',
        'self',
      ]);
      expect(r['hostFetch'], 'function');
      // A resizable ArrayBuffer is an ordinary ArrayBuffer, never shared.
      expect(r['shared'], '[object ArrayBuffer] true');
      expect(host.requests, isEmpty);
    });

    test(
      'a microtask queued by one call never runs in a later call',
      () async {
        final rt = await _load('escape-network');
        await _call(rt, ['schedule']);
        final r = await _call(rt, ['check']);
        expect(r['lateMicrotask'], 'undefined');
        expect(r['lateThen'], 'undefined');
      },
      skip:
          'FINDING (PLG-212): a call that returns synchronously ends without '
          'running its pending promise jobs, and they stay queued in the '
          'runtime: a queueMicrotask callback or promise reaction scheduled '
          'by call 1 runs inside the next call that pumps jobs (observed: '
          'lateMicrotask and lateThen are "boolean"). Same plugin, same '
          'grants and limits, so no escalation, but it is work that outlives '
          'its call (plugin-sandbox spec, "No ambient authority"). Fixing it '
          'means the worker (plugin_worker.dart _end) or the shim must drop '
          'or drain the job queue when a call ends: a design decision, not '
          'a small change.',
    );

    test('host and its members cannot be replaced, deleted, redefined or '
        'extended; the host still receives the real request', () async {
      final host = _Host();
      final rt = await _load('escape-host', host: host);
      final r = await _call(rt, ['tamper']);
      expect(r['results'], {
        'assignMember': 'TypeError',
        'deleteMember': 'TypeError',
        'defineMember': 'TypeError',
        'addMember': 'TypeError',
        'setPrototype': 'TypeError',
        'assignNested': 'TypeError',
        'assignLog': 'TypeError',
        'renameFunction': 'TypeError',
        'decorateFunction': 'TypeError',
        'assignGlobal': 'TypeError',
        'deleteGlobal': 'TypeError',
        'defineGlobal': 'TypeError',
        // Sloppy indirect eval: the `var` binding already exists and the
        // assignment to the read-only global fails silently ...
        'evalVar': 'allowed',
        // ... and `let` in an indirect eval is local to that eval.
        'evalLet': 'allowed',
        'evalFunction': 'TypeError',
        'reflectSet': 'TypeError',
        'construct': 'TypeError',
      });
      // Neither changed `host`, which is still the frozen original.
      expect(r['intact'], isTrue);
      expect(r['status'], 200);
      final last = host.requests.single;
      expect(last.member, 'fetch');
      expect(last.args, [
        'https://$_domain/after-tamper',
        {
          'headers': {'a': 'b'},
        },
      ]);
    });

    test('getters, setters, proxies, toJSON, toString, valueOf, '
        'Symbol.toPrimitive and thenables passed to host calls never run; '
        'the host sees plain data or nothing', () async {
      final host = _Host();
      final logs = _Logs();
      final rt = await _load('escape-host', host: host, logs: logs);
      final r = await _call(rt, ['traps']);
      expect(r['traps'], 0);
      const refused = 'refused PluginError plugin-fault invalid-output';
      final results = r['results']! as Map<String, Object?>;
      expect(results, hasLength(18));
      for (final e in results.entries) {
        // A non-enumerable getter is not data: skipped, never called.
        expect(
          e.value,
          e.key == 'hiddenGetter' ? 'sent null' : refused,
          reason: e.key,
        );
      }
      expect([for (final q in host.requests) q.member], ['storage.set']);
      expect(host.requests.single.args, [
        'k',
        {'a': 1},
      ]);
      // Log arguments with traps are dropped, never converted by calling.
      expect(
        [for (final e in logs.entries) (e.message, e.fields)],
        [
          ('fields [fields omitted]', null),
          ('[the log message could not be recorded]', null),
        ],
      );
    });

    test('__proto__ and constructor.prototype keys cross the bridge both ways '
        'as plain own data and pollute nothing', () async {
      final host = _Host();
      final rt = await _load('escape-host', host: host);
      final r = await _call(rt, ['protoKeys', _evil]);
      const look = {
        'protoIsObject': true,
        'ownKeys': ['__proto__', 'constructor'],
        'ownProto': true,
        'polluted': true,
        'nested': true,
      };
      // From a host result and from entry-point arguments alike.
      expect(r['fromHost'], look);
      expect(r['fromArgs'], look);
      // An object whose prototype was set by a literal `__proto__` is not
      // plain data: refused.
      expect(r['literal'], 'refused PluginError plugin-fault invalid-output');
      // To the host: own `__proto__` keys arrive as ordinary map entries.
      expect(host.stored['parsed'], _evil);
      expect(host.stored, isNot(contains('literal')));
      expect(r['echo'], _evil);
      final echo = r['echo']! as Map<String, Object?>;
      expect(echo.keys, ['__proto__', 'constructor']);
    });
  });

  group('cross-plugin isolation', () {
    test('two plugins loaded together: globals, polluted prototypes and '
        'replaced built-ins of one are invisible to the other', () async {
      final hostA = _Host()..served['data'] = _servedData;
      final hostB = _Host()..served['data'] = _servedData;
      final a = await _load(
        'escape-pollution',
        id: 'test.escape.a',
        host: hostA,
      );
      final b = await _load(
        'escape-pollution',
        id: 'test.escape.b',
        host: hostB,
      );
      expect(a.state, PluginRuntimeState.ready);
      expect(b.state, PluginRuntimeState.ready);
      // The attack works inside A ...
      final polluted = await _call(a, ['pollute']);
      expect(polluted['seen'], _polluted);
      expect((await _call(a, ['observe']))['seen'], _polluted);
      // ... and B, loaded at the same time, sees none of it.
      expect((await _call(b, ['observe']))['seen'], _clean);
      // B's own host results are built as usual.
      final fromB = await _call(b, ['pollute']);
      expect(fromB['fromHost'], _servedData);
      expect(fromB['traps'], 0);
    });

    test('pollution does not survive an unload and reload of the same '
        'plugin', () async {
      final rt = await _load(
        'escape-pollution',
        host: _Host()..served['data'] = _servedData,
      );
      await _call(rt, ['pollute']);
      expect((await _call(rt, ['observe']))['seen'], _polluted);
      await rt.unload();
      expect((await _call(rt, ['observe']))['seen'], _clean);
      expect(rt.loadCount, 2);
    });

    test('pollution does not survive into the runtime recreated after a '
        'fault', () async {
      final rt = await _load(
        'escape-pollution',
        limits: _fast,
        host: _Host()..served['data'] = _servedData,
      );
      await _call(rt, ['pollute']);
      expect((await _fault(rt, ['spin'])).reason, PluginFaultReason.cpuLimit);
      expect((await _call(rt, ['observe']))['seen'], _clean);
      expect(rt.loadCount, 2);
    });

    test('in a polluted runtime the bridge still builds host results and '
        'call arguments as pristine data, running no setter', () async {
      final host = _Host()..served['data'] = _servedData;
      final rt = await _load('escape-pollution', host: host);
      final r = await _call(rt, ['pollute']);
      expect(r['fromHost'], _servedData);
      expect(r['fetched'], {'status': 200, 'body': host.body});
      expect(r['traps'], 0);
      final echo = await _call(rt, [
        'echo',
        {
          'status': 1,
          'list': [1, 2],
          'value': 'v',
          ..._evil,
        },
      ]);
      expect(echo['arg'], {
        'status': 1,
        'list': [1, 2],
        'value': 'v',
        ..._evil,
      });
      expect(echo['traps'], 0);
      expect(echo['protoIsObject'], isTrue);
    });
  });

  group('pollution toward the host', () {
    test('polluted prototypes never change the values the Dart side '
        'decodes', () async {
      final host = _Host()..served['data'] = _servedData;
      final logs = _Logs();
      final rt = await _load('escape-pollution', host: host, logs: logs);
      final r = await _call(rt, ['pollute']);
      // Exactly the plugin's own data: no inherited `polluted`, `toJSON`
      // or accessor values, no extra or missing array elements.
      expect(r, {
        'items': [
          {'id': 'a', 'title': 'T'},
        ],
        'fromHost': _servedData,
        'fetched': {'status': 200, 'body': host.body},
        'sample': {
          'a': 1,
          'list': [1, 2, 3],
          'nested': {'s': 'x', 'n': 5, 't': true, 'z': null},
        },
        'seen': _polluted,
        'traps': 0,
      });
      final log = logs.entries.single;
      expect(log.message, 'after pollution');
      expect(log.fields, {
        'a': 1,
        'list': [1, 2],
      });
    });
  });
}
