/// The `sandbox-results.json` vector file (task REF-111 of
/// add-reference-plugins): what the sandbox shim (`golpo_qjs.c`) makes of a
/// plugin's code and of the values it returns, run by the app's native shim
/// (`packages/golpo_plugin_host/test/native/sandbox_vectors_test.dart`) and by
/// the plugin SDK's harness engine, the same shim compiled to WebAssembly
/// (`packages/plugin_sdk/test/harness-engine.test.ts`). Both must give
/// exactly the expected outcome, so "it works in the harness" means "it works
/// in the app".
///
/// Two parts:
///
/// * `globalSurface`: the complete own global surface of a fresh sandbox
///   (`ownKeys`, the sorted `Reflect.ownKeys(globalThis).map(String)`, before
///   any host object is installed) and the names that must stay unreachable
///   (`forbidden`). The shim test reads [sandboxGlobals] and
///   [sandboxForbiddenGlobals] from here, so the list exists once.
/// * `cases`: a script and the expected outcome of calling its global
///   function `result`, written by hand from `golpo_qjs.h` ("Values leaving
///   the sandbox", "Values entering the sandbox", the limits and fault
///   codes), never by running the code under test.
///
/// How a case runs (both sides, see `vectors/README.md`): a fresh sandbox
/// with the `sandbox` header's limits; `host` installed with no members and
/// apiVersion `1.0`; the script evaluated as a strict classic script named
/// `bundle.js` (its completion value is ignored); then `result` called with
/// `argsJson` (default `[]`), and while the call is pending: run pending jobs
/// (a non-OK outcome is the result), poll, and stop when nothing ran.
library;

import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import 'vectors_support.dart';

/// Limits the cases assume (names as in the SDK's `policy/limits.json`).
const sandboxValueLimits = <String, int>{
  'maxPluginValueBytes': maxPluginValueBytes,
  'maxPluginValueDepth': maxPluginValueDepth,
  'maxPluginValueItems': maxPluginValueItems,
};

/// The sandbox every case runs in: a smaller heap than a plugin's so the
/// memory case is quick, the plugin stack limit, and a CPU budget long
/// enough for the largest value case on a slow machine.
const _sandbox = <String, int>{
  'memoryBytes': 32 * 1024 * 1024,
  'stackBytes': pluginStackLimitBytes,
  'cpuBudgetMs': 5000,
};

/// Names that no path from plugin code may reach (golpo_qjs.h, "never
/// added"; plus host and Node, Deno, Bun and browser globals). Node's
/// `global` is not listed because `RegExp.prototype.global` is a legitimate
/// property of that name (the shim test walks every reachable property);
/// the SDK test checks the global binding itself.
const sandboxForbiddenGlobals = <String>[
  'WebAssembly',
  'SharedArrayBuffer',
  'Atomics',
  'WeakRef',
  'FinalizationRegistry',
  'std',
  'os',
  'require',
  'process',
  'module',
  'exports',
  'performance',
  'fetch',
  'XMLHttpRequest',
  'WebSocket',
  'EventSource',
  'setTimeout',
  'setInterval',
  'setImmediate',
  'atob',
  'btoa',
  'DOMException',
  'gc',
  'print',
  'console',
  'navigator',
  'scriptArgs',
  'bjson',
  'Deno',
  'Bun',
  'Buffer',
  'importScripts',
];

/// The complete own global surface of a fresh sandbox (golpo_qjs.h lists
/// the intrinsics), sorted, without the `Symbol(Symbol.toStringTag)` key. A
/// change here is a security review item.
const sandboxGlobals = <String>[
  'AggregateError',
  'Array',
  'ArrayBuffer',
  'AsyncDisposableStack',
  'BigInt',
  'BigInt64Array',
  'BigUint64Array',
  'Boolean',
  'DataView',
  'Date',
  'DisposableStack',
  'Error',
  'EvalError',
  'Float16Array',
  'Float32Array',
  'Float64Array',
  'Function',
  'Infinity',
  'Int16Array',
  'Int32Array',
  'Int8Array',
  'InternalError',
  'Iterator',
  'JSON',
  'Map',
  'Math',
  'NaN',
  'Number',
  'Object',
  'Promise',
  'Proxy',
  'RangeError',
  'ReferenceError',
  'Reflect',
  'RegExp',
  'Set',
  'String',
  'SuppressedError',
  'Symbol',
  'SyntaxError',
  'TypeError',
  'URIError',
  'Uint16Array',
  'Uint32Array',
  'Uint8Array',
  'Uint8ClampedArray',
  'WeakMap',
  'WeakSet',
  'decodeURI',
  'decodeURIComponent',
  'encodeURI',
  'encodeURIComponent',
  'escape',
  'eval',
  'globalThis',
  'isFinite',
  'isNaN',
  'parseFloat',
  'parseInt',
  'queueMicrotask',
  'undefined',
  'unescape',
];

class _Builder {
  final cases = <Map<String, Object?>>[];

  void add(
    String name,
    String description,
    String script,
    Map<String, Object?> expected, {
    String? argsJson,
  }) => cases.add({
    'name': name,
    'description': description,
    'script': script,
    'argsJson': ?argsJson,
    'expected': expected,
  });

  /// `result` returns [expr]; the outcome is OK with exactly [json].
  void ok(String name, String description, String expr, String json) => add(
    name,
    description,
    'function result() { return $expr; }',
    {'code': 'OK', 'json': json},
  );

  /// `result` returns [expr]; the serializer refuses it.
  void refused(
    String name,
    String description,
    String expr,
    String reason,
    String path, {
    String detail = 'NONE',
    String? prelude,
  }) => add(
    name,
    description,
    '${prelude == null ? '' : '$prelude\n'}function result() { return $expr; }',
    {'code': 'E_REJECTED', 'reason': reason, 'detail': detail, 'path': path},
  );
}

/// The whole file.
Map<String, Object?> sandboxResultVectors() {
  final b = _Builder();
  _plain(b);
  _accessors(b);
  _shapes(b);
  _types(b);
  _limits(b);
  _inbound(b);
  _errors(b);
  _faults(b);
  return {
    'format': vectorFormat,
    'note':
        'Generated by tools/plugin-fixtures (make plugin-fixtures); do not '
        'edit by hand. Schema: vectors/README.md.',
    'limits': sandboxValueLimits,
    'sandbox': _sandbox,
    'apiVersion': '1.0',
    'globalSurface': {
      'ownKeys': sandboxGlobals,
      'forbidden': sandboxForbiddenGlobals,
    },
    'cases': b.cases,
  };
}

void _plain(_Builder b) {
  b
    ..ok(
      'plain-object',
      'Plain data leaves as compact JSON.',
      '{ title: "A", n: 1, ok: true, none: null, list: [1, "2"] }',
      '{"title":"A","n":1,"ok":true,"none":null,"list":[1,"2"]}',
    )
    ..ok(
      'numbers-as-ecmascript',
      'Numbers are written as Number::toString: 1.0 is 1, -0 is 0, 1e21 '
          'keeps its exponent.',
      '[1.0, -0, 1e21, 0.1, 1e-7, 2 ** 53]',
      '[1,0,1e+21,0.1,1e-7,9007199254740992]',
    )
    ..ok(
      'key-order',
      "Own keys in the engine's order: integer keys ascending, then "
          'insertion order.',
      '{ b: 1, 2: 2, a: 3, 1: 4 }',
      '{"1":4,"2":2,"b":1,"a":3}',
    )
    ..ok(
      'undefined-property-omitted',
      'A property holding undefined is omitted.',
      '{ a: undefined, b: 1 }',
      '{"b":1}',
    )
    ..add(
      'top-level-undefined',
      'A top-level undefined gives no JSON at all.',
      'function result() { return undefined; }',
      {'code': 'OK', 'json': null},
    )
    ..ok(
      'non-enumerable-skipped',
      'Non-enumerable properties are skipped unread.',
      'Object.defineProperty({ a: 1 }, "hidden", { value: 2, '
          'enumerable: false })',
      '{"a":1}',
    )
    ..ok(
      'non-enumerable-getter-skipped',
      'A non-enumerable getter is skipped and never called.',
      'Object.defineProperty({ a: 1 }, "g", { get() { throw new '
          'Error("ran"); }, enumerable: false })',
      '{"a":1}',
    )
    ..ok(
      'null-prototype-object',
      'An object with a null prototype is accepted.',
      'Object.assign(Object.create(null), { a: 1 })',
      '{"a":1}',
    )
    ..ok(
      'proto-own-key',
      'A __proto__ own data property is written as a key.',
      'JSON.parse(\'{"__proto__": 1, "a": 2}\')',
      '{"__proto__":1,"a":2}',
    )
    ..ok(
      'same-object-twice',
      'The same object reached twice without a cycle is written twice.',
      '(() => { const o = { x: 1 }; return { a: o, b: [o] }; })()',
      '{"a":{"x":1},"b":[{"x":1}]}',
    )
    ..ok(
      'array-extra-properties-ignored',
      'Other own properties of an array are ignored.',
      '(() => { const a = [1, 2]; a.extra = 3; return a; })()',
      '[1,2]',
    )
    ..ok(
      'string-escapes',
      'Strings are escaped as JSON requires.',
      r'"q\"b\\s\n\u0001é"',
      '"q\\"b\\\\s\\n\\u0001é"',
    )
    ..add(
      'async-result',
      'A promise is settled through the job queue and its value returned.',
      'async function result() { await null; return { done: true }; }',
      {'code': 'OK', 'json': '{"done":true}'},
    )
    ..add(
      'prototype-tojson-ignored',
      'toJSON on Object.prototype is never called (no JSON.stringify).',
      'Object.prototype.toJSON = function () { return "hijacked"; };\n'
          'function result() { return { a: 1 }; }',
      {'code': 'OK', 'json': '{"a":1}'},
    )
    ..add(
      'prototype-getter-ignored',
      'A getter planted on Object.prototype is never read.',
      'Object.defineProperty(Object.prototype, "a", { get() { throw new '
          'Error("ran"); } });\nfunction result() { return { b: 1 }; }',
      {'code': 'OK', 'json': '{"b":1}'},
    );
}

void _accessors(_Builder b) {
  b
    ..refused(
      'getter',
      'An object with an accessor property is refused, the getter unread.',
      '{ get a() { return 1; } }',
      'ACCESSOR',
      r'$.a',
    )
    ..refused(
      'setter-only',
      'A setter alone is an accessor too.',
      '{ set a(v) {} }',
      'ACCESSOR',
      r'$.a',
    )
    ..refused(
      'nested-getter-path',
      'The path names where the accessor was found.',
      '{ items: [{ title: "x" }, { get title() { return "y"; } }] }',
      'ACCESSOR',
      r'$.items[1].title',
    )
    ..refused(
      'array-index-getter',
      'An accessor at an array index is refused.',
      'Object.defineProperty([0], "0", { get() { return 1; }, '
          'enumerable: true })',
      'ACCESSOR',
      r'$[0]',
    )
    ..refused(
      'quoted-key-path',
      'A key that is not an identifier is quoted in the path.',
      '{ "a b": { get x() { return 1; } } }',
      'ACCESSOR',
      r'$["a b"].x',
    )
    ..refused(
      'proxy',
      'A Proxy is refused before any trap can fire.',
      'new Proxy({}, { ownKeys() { throw new Error("trap"); } })',
      'PROXY',
      r'$',
    )
    ..refused(
      'revoked-proxy',
      'A revoked Proxy is refused too.',
      '(() => { const r = Proxy.revocable({}, {}); r.revoke(); return '
          'r.proxy; })()',
      'PROXY',
      r'$',
    )
    ..refused(
      'nested-proxy',
      'A Proxy inside a value is refused where it is.',
      '{ p: new Proxy([], {}) }',
      'PROXY',
      r'$.p',
    )
    ..refused(
      'own-tojson-function',
      'An own toJSON is just a function-valued property: refused.',
      '{ a: 1, toJSON() { return 1; } }',
      'UNSUPPORTED_TYPE',
      r'$.toJSON',
      detail: 'FUNCTION',
    );
}

void _shapes(_Builder b) {
  b
    ..refused(
      'cycle',
      'An object that contains itself is refused.',
      '(() => { const o = { a: 1 }; o.self = o; return o; })()',
      'CYCLE',
      r'$.self',
    )
    ..refused(
      'array-cycle',
      'An array that contains itself is refused.',
      '(() => { const a = [1]; a.push({ back: a }); return a; })()',
      'CYCLE',
      r'$[1].back',
    )
    ..refused(
      'sparse-array',
      'A hole in an array is refused.',
      '[1, , 3]',
      'UNSUPPORTED_TYPE',
      r'$[1]',
      detail: 'ARRAY_HOLE',
    )
    ..refused(
      'undefined-element',
      'undefined as an array element is refused.',
      '[undefined]',
      'UNSUPPORTED_TYPE',
      r'$[0]',
      detail: 'UNDEFINED',
    )
    ..refused(
      'class-instance',
      'An object with a foreign prototype (a class instance) is refused.',
      '(() => { class Book { constructor() { this.t = 1; } } return new '
          'Book(); })()',
      'UNSUPPORTED_TYPE',
      r'$',
      detail: 'PROTOTYPE',
    )
    ..refused(
      'replaced-prototype',
      'An object whose prototype was replaced is refused.',
      'Object.setPrototypeOf({ a: 1 }, { b: 2 })',
      'UNSUPPORTED_TYPE',
      r'$',
      detail: 'PROTOTYPE',
    )
    ..refused(
      'array-subclass',
      'An array with a foreign prototype is refused.',
      'Object.setPrototypeOf([1], Object.create(Array.prototype))',
      'UNSUPPORTED_TYPE',
      r'$',
      detail: 'PROTOTYPE',
    )
    ..refused(
      'symbol-key',
      'An enumerable symbol-keyed property is refused; the path marks the '
          'symbol key.',
      '{ a: 1, [Symbol("s")]: 2 }',
      'UNSUPPORTED_TYPE',
      r'$[symbol]',
      detail: 'SYMBOL_KEY',
    );
}

void _types(_Builder b) {
  b
    ..refused(
      'bigint',
      'BigInt is refused.',
      '{ n: 1n }',
      'UNSUPPORTED_TYPE',
      r'$.n',
      detail: 'BIGINT',
    )
    ..refused(
      'symbol-value',
      'A symbol value is refused.',
      '[Symbol("s")]',
      'UNSUPPORTED_TYPE',
      r'$[0]',
      detail: 'SYMBOL',
    )
    ..refused(
      'function-value',
      'A function is refused.',
      '{ f() {} }',
      'UNSUPPORTED_TYPE',
      r'$.f',
      detail: 'FUNCTION',
    )
    ..refused(
      'nan',
      'NaN is refused.',
      '[NaN]',
      'UNSUPPORTED_TYPE',
      r'$[0]',
      detail: 'NON_FINITE',
    )
    ..refused(
      'infinity',
      'Infinity is refused.',
      '{ x: -Infinity }',
      'UNSUPPORTED_TYPE',
      r'$.x',
      detail: 'NON_FINITE',
    )
    ..refused(
      'date',
      'A Date is an exotic object: refused.',
      '{ at: new Date(0) }',
      'UNSUPPORTED_TYPE',
      r'$.at',
      detail: 'EXOTIC',
    )
    ..refused(
      'map',
      'A Map is refused.',
      'new Map([[1, 2]])',
      'UNSUPPORTED_TYPE',
      r'$',
      detail: 'EXOTIC',
    )
    ..refused(
      'typed-array',
      'A typed array is refused.',
      'new Uint8Array(2)',
      'UNSUPPORTED_TYPE',
      r'$',
      detail: 'EXOTIC',
    )
    ..refused(
      'error-object',
      'An Error object is refused.',
      'new Error("e")',
      'UNSUPPORTED_TYPE',
      r'$',
      detail: 'EXOTIC',
    )
    ..refused(
      'boxed-number',
      'A boxed primitive is refused.',
      'new Number(1)',
      'UNSUPPORTED_TYPE',
      r'$',
      detail: 'EXOTIC',
    )
    ..refused(
      'lone-surrogate',
      'A string with a lone surrogate is refused.',
      r'{ s: "a\ud800" }',
      'INVALID_STRING',
      r'$.s',
    );
}

void _limits(_Builder b) {
  String nest(int n) => '${'[' * n}${']' * n}';
  b
    ..ok(
      'depth-at-limit',
      '$maxPluginValueDepth nested containers (the outermost counts 1) are '
          'accepted.',
      nest(maxPluginValueDepth),
      nest(maxPluginValueDepth),
    )
    ..refused(
      'depth-over-limit',
      'One more level is refused as too deep.',
      nest(maxPluginValueDepth + 1),
      'TOO_DEEP',
      r'$' + '[0]' * maxPluginValueDepth,
    )
    ..ok(
      'items-at-limit',
      '$maxPluginValueItems array elements over the whole value are accepted.',
      '[new Array(${maxPluginValueItems - 1}).fill(0)]',
      '[[${List.filled(maxPluginValueItems - 1, '0').join(',')}]]',
    )
    ..refused(
      'items-over-limit',
      'Elements are summed over the whole value: one more is refused.',
      '[new Array($maxPluginValueItems).fill(0)]',
      'TOO_MANY_ITEMS',
      r'$[0]',
    )
    ..refused(
      'bytes-over-limit',
      'Output beyond $maxPluginValueBytes bytes is refused.',
      '"x".repeat($maxPluginValueBytes)',
      'TOO_LARGE',
      r'$',
    );
}

void _inbound(_Builder b) {
  b
    ..add(
      'arguments-proto-key',
      'An argument key __proto__ becomes an own data property (no '
          'prototype change).',
      'function result(o) { return [Object.keys(o), '
          'Object.getPrototypeOf(o) === Object.prototype]; }',
      {'code': 'OK', 'json': '[["__proto__"],true]'},
      argsJson: '[{"__proto__":{"x":1}}]',
    )
    ..add(
      'arguments-setter-never-runs',
      'A setter planted on Object.prototype never runs while arguments are '
          'built.',
      'let hit = false;\nObject.defineProperty(Object.prototype, "q", '
          '{ set(v) { hit = true; } });\nfunction result(o) { return '
          '[hit, Object.keys(o)]; }',
      {'code': 'OK', 'json': '[false,["q"]]'},
      argsJson: '[{"q":1}]',
    )
    ..add(
      'arguments-duplicate-key',
      'Arguments with a repeated key are refused at that key and nothing '
          'runs.',
      'function result(o) { return o; }',
      {
        'code': 'E_INVALID_ARGUMENT',
        'reason': 'DUPLICATE_KEY',
        'detail': 'NONE',
        'path': r'$[0].a',
      },
      argsJson: '[{"a":1,"a":2}]',
    )
    ..add(
      'arguments-malformed',
      'Arguments that are not strict JSON are refused.',
      'function result(o) { return o; }',
      {
        'code': 'E_INVALID_ARGUMENT',
        'reason': 'MALFORMED_JSON',
        'detail': 'NONE',
      },
      argsJson: '[NaN]',
    );
}

void _errors(_Builder b) {
  b
    ..add(
      'thrown-error',
      'A thrown Error gives its name and message.',
      'function result() { throw new TypeError("bad input"); }',
      {'code': 'E_EXCEPTION', 'name': 'TypeError', 'message': 'bad input'},
    )
    ..add(
      'thrown-string',
      'A thrown primitive gives no name and its string form.',
      'function result() { throw "boom"; }',
      {'code': 'E_EXCEPTION', 'name': '', 'message': 'boom'},
    )
    ..add(
      'rejected-promise',
      'A rejected promise is an exception too.',
      'async function result() { await null; throw new RangeError("late"); }',
      {'code': 'E_EXCEPTION', 'name': 'RangeError', 'message': 'late'},
    )
    ..add(
      'thrown-plugin-error',
      'A thrown host.PluginError carries its record (origin, code, reason, '
          'retryAfterSeconds).',
      'function result() { throw host.PluginError("network", "offline", '
          '{ reason: "offline", retryAfterSeconds: 5 }); }',
      {
        'code': 'E_EXCEPTION',
        'name': 'PluginError',
        'message': 'offline',
        'json':
            '{"origin":"plugin","code":"network","reason":"offline",'
            '"retryAfterSeconds":5}',
      },
    )
    ..add(
      'plugin-error-look-alike',
      'An Error with its own code property is not a PluginError: no record.',
      'function result() { const e = new Error("x"); e.code = "network"; '
          'throw e; }',
      {'code': 'E_EXCEPTION', 'name': 'Error', 'message': 'x', 'json': null},
    )
    ..add(
      'not-a-function',
      'A result that is not a global function is not found.',
      'var result = 1;',
      {'code': 'E_NOT_FOUND'},
    )
    ..add(
      'lexical-binding-not-found',
      'A let/const binding is not a property of the global object.',
      'const result = () => 1;',
      {'code': 'E_NOT_FOUND'},
    )
    ..add(
      'never-settles',
      'A promise with no job pending and no host request stays pending.',
      'function result() { return new Promise(() => {}); }',
      {'code': 'PENDING'},
    );
}

void _faults(_Builder b) {
  b
    ..add(
      'stack-overflow-uncatchable',
      'Exceeding the stack limit faults the sandbox; catch and finally do '
          'not run.',
      'let ran = false;\nfunction f() { return f() + 1; }\nfunction result() '
          '{ try { f(); } catch (e) { return "caught"; } finally { ran = '
          'true; } }',
      {'code': 'E_STACK', 'fault': 'E_STACK'},
    )
    ..add(
      'json-parse-stack-overflow',
      'Native recursion (JSON.parse of deep nesting) hits the same stack '
          'limit.',
      'function result() { try { return JSON.parse("[".repeat(1000000)); } '
          'catch (e) { return "caught"; } }',
      {'code': 'E_STACK', 'fault': 'E_STACK'},
    )
    ..add(
      'memory-limit-uncatchable',
      'Exceeding the heap limit faults the sandbox; the error cannot be '
          'caught.',
      'function result() { const a = []; try { for (;;) a.push(new '
          'Array(100000).fill(a.length)); } catch (e) { return "caught"; } }',
      {'code': 'E_MEMORY', 'fault': 'E_MEMORY'},
    );
}
