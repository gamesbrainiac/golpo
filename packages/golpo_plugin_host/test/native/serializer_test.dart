/// Tests of the value boundary of the sandbox shim (task 2.4 of
/// add-plugin-runtime, design D3): the structural serializer for values
/// leaving the sandbox and the pristine creation of host arguments. The rules
/// are documented in native/golpo_qjs.h ("Values leaving the sandbox",
/// "Values entering the sandbox").
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:golpo_bdd/performance_budget.dart';
import 'package:golpo_plugin_host/src/native/quickjs_bindings.dart';
import 'package:golpo_plugin_host/src/policy.dart';
import 'package:test/test.dart';

import '../support/shim.dart';

const _mib = 1024 * 1024;

/// Creates a sandbox freed after the test, with a hit counter that every
/// hostile hook below increments if it ever runs.
Sandbox _sandbox({
  int memoryLimit = 64 << 20,
  Duration budget = const Duration(seconds: 10),
}) {
  final sb = Sandbox(memoryLimit: memoryLimit, budget: budget);
  addTearDown(() => expect(sb.free(), GOLPO_QJS_OK));
  final setup = sb.eval('''
    globalThis.hits = 0;
    globalThis.hit = () => { hits++; return 1; };
    function id(x) { return x; }
    function echo(...a) { return a; }
    0;
  ''');
  expect(setup.code, GOLPO_QJS_OK, reason: '$setup');
  return sb;
}

/// Evaluates [expr] and serializes its value.
ShimResult _out(Sandbox sb, String expr) => sb.eval('($expr)');

int _hits(Sandbox sb) => sb.eval('hits').value! as int;

/// The sandbox is healthy and still runs code.
void _expectUsable(Sandbox sb) {
  expect(sb.fault, GOLPO_QJS_OK);
  expect(sb.eval('6 * 7').value, 42);
}

void _expectRejected(
  ShimResult r, {
  required int reason,
  int detail = GOLPO_QJS_DETAIL_NONE,
  String? path,
  int code = GOLPO_QJS_E_REJECTED,
  String? context,
}) {
  final why = '${context ?? ''} $r';
  expect(r.code, code, reason: why);
  expect(r.reason, reason, reason: why);
  expect(r.detail, detail, reason: why);
  expect(r.json, isNull, reason: why);
  if (path != null) expect(r.path, path, reason: why);
  expect(r.path, isNotNull, reason: why);
  expect(r.path!.length, lessThanOrEqualTo(GOLPO_QJS_MAX_PATH_BYTES));
  expect(r.path, matches(RegExp(r'^[\x20-\x7e]+$')), reason: why);
}

/// A value nested [n] containers deep: `[[...[0]...]]`.
String _nestedArrays(int n) =>
    '(() => { let v = 0; for (let i = 0; i < $n; i++) v = [v]; return v; })()';

String _nestedObjects(int n) =>
    '(() => { let v = 0; for (let i = 0; i < $n; i++) v = {k: v}; '
    'return v; })()';

/// Calls the plugin function [fn] with the raw argument bytes [args].
ShimResult _callRaw(Sandbox sb, String fn, Uint8List args) {
  final name = NativeBytes(fn);
  final a = NativeBytes.raw(args);
  final out = calloc<golpo_qjs_result>();
  try {
    final code = golpo_qjs_call(
      sb.handle,
      name.chars,
      name.length,
      a.chars,
      a.length,
      out,
    );
    final r = out.ref;
    String? text(Pointer<Char> p, int len) => p == nullptr
        ? null
        : utf8.decode(p.cast<Uint8>().asTypedList(len), allowMalformed: true);
    return ShimResult(
      code,
      text(r.json, r.json_len),
      text(r.error_name, r.error_name_len) ?? '',
      text(r.error_message, r.error_message_len) ?? '',
      text(r.error_stack, r.error_stack_len) ?? '',
      reason: r.reason,
      detail: r.detail,
      path: text(r.error_path, r.error_path_len),
    );
  } finally {
    golpo_qjs_result_free(out);
    calloc.free(out);
    name.free();
    a.free();
  }
}

/// Random plain JSON within the limits (fixed seed in the caller).
class _Gen {
  _Gen(this.rnd);

  final Random rnd;
  int items = 0;

  static const _specials = [
    '',
    '__proto__',
    'constructor',
    'toJSON',
    '0',
    '12',
    'length',
    'a b',
    '"q"',
    r'back\slash',
    '\u0000',
    '\u2028\u2029',
    'é',
    '𝄞',
    '\uFEFF',
    '\u202E',
  ];

  String string() {
    if (rnd.nextInt(5) == 0) return _specials[rnd.nextInt(_specials.length)];
    final n = rnd.nextInt(12);
    final b = StringBuffer();
    for (var i = 0; i < n; i++) {
      switch (rnd.nextInt(6)) {
        case 0:
          b.writeCharCode(rnd.nextInt(0x20)); // control characters
        case 1:
          b.writeCharCode(0x20 + rnd.nextInt(0x60)); // ASCII
        case 2:
          b.writeCharCode(0xA0 + rnd.nextInt(0xD800 - 0xA0)); // BMP
        case 3:
          b.writeCharCode(0xE000 + rnd.nextInt(0x2000)); // after surrogates
        case 4:
          b.writeCharCode(0x10000 + rnd.nextInt(0x100000 - 0x10000)); // astral
        default:
          b.write(['"', r'\', '/', '\n', '\u2028'][rnd.nextInt(5)]);
      }
    }
    return b.toString();
  }

  num number() {
    switch (rnd.nextInt(6)) {
      case 0:
        return rnd.nextInt(1 << 31) - (1 << 30);
      case 1:
        return (rnd.nextInt(1 << 32) * (1 << 21)) * (rnd.nextBool() ? 1 : -1);
      case 2:
        return rnd.nextDouble() * pow(10, rnd.nextInt(600) - 300);
      case 3:
        return -rnd.nextDouble();
      case 4:
        return [
          0,
          1,
          -1,
          0.5,
          1e21,
          1e-7,
          5e-324,
          1.7976931348623157e308,
          9007199254740991,
        ][rnd.nextInt(9)];
      default:
        return rnd.nextInt(1000);
    }
  }

  Object? value(int depth) {
    final kind = rnd.nextInt(depth >= 6 ? 5 : 8);
    switch (kind) {
      case 0:
        return null;
      case 1:
        return rnd.nextBool();
      case 2:
        return number();
      case 3:
      case 4:
        return string();
      case 5:
      case 6:
        final n = rnd.nextInt(6);
        items += n;
        return [for (var i = 0; i < n; i++) value(depth + 1)];
      default:
        final n = rnd.nextInt(6);
        final m = <String, Object?>{};
        for (var i = 0; i < n; i++) {
          m[string()] = value(depth + 1);
        }
        items += m.length;
        return m;
    }
  }
}

void main() {
  test('the C limits equal the policy constants', () {
    expect(GOLPO_QJS_API_VERSION, 7);
    expect(golpo_qjs_api_version(), GOLPO_QJS_API_VERSION);
    expect(GOLPO_QJS_MAX_VALUE_BYTES, maxPluginValueBytes);
    expect(GOLPO_QJS_MAX_VALUE_DEPTH, maxPluginValueDepth);
    expect(GOLPO_QJS_MAX_VALUE_ITEMS, maxPluginValueItems);
    expect(GOLPO_QJS_MAX_ARGS_BYTES, maxPluginValueBytes);
  });

  group('accepted values', () {
    // (expression, exact JSON text)
    final cases = <(String, String)>[
      ('null', 'null'),
      ('true', 'true'),
      ('false', 'false'),
      ('0', '0'),
      ('-0', '0'),
      ('42', '42'),
      ('-2147483648', '-2147483648'),
      ('1.5', '1.5'),
      ('1.0', '1'),
      ('0.1 + 0.2', '0.30000000000000004'),
      ('1e21', '1e+21'),
      ('1e20', '100000000000000000000'),
      ('-1e-7', '-1e-7'),
      ('2 ** 53', '9007199254740992'),
      ('Number.MAX_SAFE_INTEGER', '9007199254740991'),
      ('Number.MAX_VALUE', '1.7976931348623157e+308'),
      ('Number.MIN_VALUE', '5e-324'),
      ('-Number.MAX_VALUE', '-1.7976931348623157e+308'),
      ("''", '""'),
      ("'é ✓ 𝄞'", '"é ✓ 𝄞"'),
      (r"'\u0000\u0001\b\f\n\r\t\u001f'", r'"\u0000\u0001\b\f\n\r\t\u001f"'),
      (r"""'\"\\/'""", r'"\"\\/"'),
      (r"'\u007f\u2028\u2029\ufeff'", '"\u007f\u2028\u2029\ufeff"'),
      (r"'\ud834\udd1e'", '"𝄞"'),
      ("'a'.repeat(3) + 'b'", '"aaab"'),
      ('[]', '[]'),
      ('{}', '{}'),
      (
        '[1, "two", {three: 3}, [null, true]]',
        '[1,"two",{"three":3},[null,true]]',
      ),
      ('{b: 1, 2: 2, a: 3, 1: 4}', '{"1":4,"2":2,"b":1,"a":3}'),
      ('{a: undefined, b: 1, c: undefined}', '{"b":1}'),
      ('Object.assign(Object.create(null), {x: 1})', '{"x":1}'),
      ('Object.freeze({x: [1]})', '{"x":[1]}'),
      (
        "Object.defineProperty({a: 1}, 'hidden', "
            '{get() { hit(); }, enumerable: false})',
        '{"a":1}',
      ),
      (
        "Object.defineProperty({a: 1}, 'toJSON', "
            '{value() { hit(); return 9; }, enumerable: false})',
        '{"a":1}',
      ),
      ("Object.defineProperty({a: 1}, Symbol('s'), {value: 2})", '{"a":1}'),
      ('Object.assign([1, 2], {extra: 3})', '[1,2]'),
      ("Object.defineProperty([1], 'x', {get() { hit(); }})", '[1]'),
      (
        "Object.defineProperty([1, 2], '1', {value: 7, enumerable: false})",
        '[1,7]',
      ),
      (
        '(() => { const a = {x: 1}; return {p: a, q: [a, a]}; })()',
        '{"p":{"x":1},"q":[{"x":1},{"x":1}]}',
      ),
      ("{'__proto__': 1}", '{}'), // literal __proto__ sets the prototype
      ("{['__proto__']: 1}", '{"__proto__":1}'),
      ("({'a\"b': 1, '': 2})", r'{"a\"b":1,"":2}'),
      (
        "(() => { const o = {}; o['\\u0000'] = 1; return o; })()",
        r'{"\u0000":1}',
      ),
    ];
    for (final (expr, json) in cases) {
      test(expr, () {
        final sb = _sandbox();
        final r = _out(sb, expr);
        expect(r.code, GOLPO_QJS_OK, reason: '$r');
        expect(r.json, json);
        expect(r.reason, GOLPO_QJS_REASON_NONE);
        expect(r.path, isNull);
        jsonDecode(r.json!); // Dart's strict reader accepts the text
        expect(_hits(sb), 0);
      });
    }

    test('a top-level undefined has no JSON', () {
      final sb = _sandbox();
      final r = _out(sb, 'undefined');
      expect(r.code, GOLPO_QJS_OK);
      expect(r.json, isNull);
    });

    test('a promise result settles and is serialized structurally', () {
      final sb = _sandbox();
      sb.eval('''
        async function good() { await null; return {ok: [1]}; }
        async function bad() { await null; return {get g() { hit(); }}; }
      ''');
      expect(sb.callAndSettle('good').json, '{"ok":[1]}');
      _expectRejected(
        sb.callAndSettle('bad'),
        reason: GOLPO_QJS_REASON_ACCESSOR,
        path: r'$.g',
      );
      expect(_hits(sb), 0);
      _expectUsable(sb);
    });
  });

  group('rejected values', () {
    const r = GOLPO_QJS_REASON_UNSUPPORTED_TYPE;
    // (expression, reason, detail, path, message fragment)
    final cases = <(String, int, int, String, String)>[
      (
        '{a: 1, get b() { hit(); return 1; }}',
        GOLPO_QJS_REASON_ACCESSOR,
        0,
        r'$.b',
        'accessor',
      ),
      (
        '{set s(v) { hit(); }}',
        GOLPO_QJS_REASON_ACCESSOR,
        0,
        r'$.s',
        'accessor',
      ),
      (
        "Object.defineProperty([1, 2], '1', {get() { hit(); }})",
        GOLPO_QJS_REASON_ACCESSOR,
        0,
        r'$[1]',
        'accessor',
      ),
      ('new Proxy({}, {})', GOLPO_QJS_REASON_PROXY, 0, r'$', 'proxy'),
      (
        '{items: [new Proxy([], {})]}',
        GOLPO_QJS_REASON_PROXY,
        0,
        r'$.items[0]',
        'proxy',
      ),
      (
        '(() => { const p = Proxy.revocable({}, {}); p.revoke(); '
            'return {p: p.proxy}; })()',
        GOLPO_QJS_REASON_PROXY,
        0,
        r'$.p',
        'proxy',
      ),
      ('{f() {}}', r, GOLPO_QJS_DETAIL_FUNCTION, r'$.f', 'function'),
      ('() => 1', r, GOLPO_QJS_DETAIL_FUNCTION, r'$', 'function'),
      ('[class A {}]', r, GOLPO_QJS_DETAIL_FUNCTION, r'$[0]', 'function'),
      (
        '{f: (() => 1).bind(null)}',
        r,
        GOLPO_QJS_DETAIL_FUNCTION,
        r'$.f',
        'function',
      ),
      ("{s: Symbol('x')}", r, GOLPO_QJS_DETAIL_SYMBOL, r'$.s', 'symbol'),
      (
        "{a: 1, [Symbol('k')]: 1}",
        r,
        GOLPO_QJS_DETAIL_SYMBOL_KEY,
        r'$[symbol]',
        'symbol',
      ),
      ('{n: 1n}', r, GOLPO_QJS_DETAIL_BIGINT, r'$.n', 'BigInt'),
      ('[2n ** 100n]', r, GOLPO_QJS_DETAIL_BIGINT, r'$[0]', 'BigInt'),
      ('NaN', r, GOLPO_QJS_DETAIL_NON_FINITE, r'$', 'non-finite'),
      (
        '{x: [Infinity]}',
        r,
        GOLPO_QJS_DETAIL_NON_FINITE,
        r'$.x[0]',
        'non-finite',
      ),
      ('{x: -Infinity}', r, GOLPO_QJS_DETAIL_NON_FINITE, r'$.x', 'non-finite'),
      ('[1, undefined]', r, GOLPO_QJS_DETAIL_UNDEFINED, r'$[1]', 'undefined'),
      ('[1, , 3]', r, GOLPO_QJS_DETAIL_ARRAY_HOLE, r'$[1]', 'hole'),
      ('new Array(3)', r, GOLPO_QJS_DETAIL_ARRAY_HOLE, r'$[0]', 'hole'),
      ('new Date(0)', r, GOLPO_QJS_DETAIL_EXOTIC, r'$', 'Date'),
      ('{r: /a/}', r, GOLPO_QJS_DETAIL_EXOTIC, r'$.r', 'RegExp'),
      ('new Map()', r, GOLPO_QJS_DETAIL_EXOTIC, r'$', 'Map'),
      ('new Set()', r, GOLPO_QJS_DETAIL_EXOTIC, r'$', 'Set'),
      ('new WeakMap()', r, GOLPO_QJS_DETAIL_EXOTIC, r'$', 'WeakMap'),
      ('new ArrayBuffer(4)', r, GOLPO_QJS_DETAIL_EXOTIC, r'$', 'ArrayBuffer'),
      ('new Uint8Array(4)', r, GOLPO_QJS_DETAIL_EXOTIC, r'$', 'Uint8Array'),
      (
        'new DataView(new ArrayBuffer(4))',
        r,
        GOLPO_QJS_DETAIL_EXOTIC,
        r'$',
        'DataView',
      ),
      ('Promise.resolve(1)', r, GOLPO_QJS_DETAIL_EXOTIC, r'$', 'Promise'),
      ("new Error('e')", r, GOLPO_QJS_DETAIL_EXOTIC, r'$', 'Error'),
      ('new Number(1)', r, GOLPO_QJS_DETAIL_EXOTIC, r'$', 'Number'),
      ("new String('s')", r, GOLPO_QJS_DETAIL_EXOTIC, r'$', 'String'),
      ('new Boolean(true)', r, GOLPO_QJS_DETAIL_EXOTIC, r'$', 'Boolean'),
      ('Object(Symbol())', r, GOLPO_QJS_DETAIL_EXOTIC, r'$', 'Symbol'),
      ('Object(1n)', r, GOLPO_QJS_DETAIL_EXOTIC, r'$', 'BigInt'),
      (
        '(function () { return arguments; })(1)',
        r,
        GOLPO_QJS_DETAIL_EXOTIC,
        r'$',
        'Arguments',
      ),
      (
        '[1, 2][Symbol.iterator]()',
        r,
        GOLPO_QJS_DETAIL_EXOTIC,
        r'$',
        'Array Iterator',
      ),
      ('new (class A {})()', r, GOLPO_QJS_DETAIL_PROTOTYPE, r'$', 'prototype'),
      ('Object.create({})', r, GOLPO_QJS_DETAIL_PROTOTYPE, r'$', 'prototype'),
      (
        'new (class B extends Array {})()',
        r,
        GOLPO_QJS_DETAIL_PROTOTYPE,
        r'$',
        'prototype',
      ),
      (
        'Object.setPrototypeOf([], null)',
        r,
        GOLPO_QJS_DETAIL_PROTOTYPE,
        r'$',
        'prototype',
      ),
      (
        '(() => { const o = {items: []}; o.self = o; return o; })()',
        GOLPO_QJS_REASON_CYCLE,
        0,
        r'$.self',
        'cyclic',
      ),
      (
        '(() => { const a = []; a.push({a}); return a; })()',
        GOLPO_QJS_REASON_CYCLE,
        0,
        r'$[0].a',
        'cyclic',
      ),
      (r"'\ud800'", GOLPO_QJS_REASON_INVALID_STRING, 0, r'$', 'surrogate'),
      (
        r"{s: 'ok\udfffok'}",
        GOLPO_QJS_REASON_INVALID_STRING,
        0,
        r'$.s',
        'surrogate',
      ),
      (
        r"{'\udc00': 1}",
        GOLPO_QJS_REASON_INVALID_STRING,
        0,
        r'$["\udc00"]',
        'surrogate',
      ),
      (
        r"['\ud834\ud834']",
        GOLPO_QJS_REASON_INVALID_STRING,
        0,
        r'$[0]',
        'surrogate',
      ),
    ];
    for (final (expr, reason, detail, path, message) in cases) {
      test(expr, () {
        final sb = _sandbox();
        final res = _out(sb, expr);
        _expectRejected(res, reason: reason, detail: detail, path: path);
        expect(res.message, contains(message));
        expect(_hits(sb), 0);
        _expectUsable(sb);
      });
    }

    test('one sandbox survives every rejection in a row', () {
      final sb = _sandbox();
      for (var round = 0; round < 3; round++) {
        for (final (expr, reason, _, _, _) in cases) {
          expect(_out(sb, expr).reason, reason, reason: expr);
        }
      }
      expect(_hits(sb), 0);
      _expectUsable(sb);
      expect(_out(sb, '{fine: [1]}').json, '{"fine":[1]}');
    });
  });

  group('paths', () {
    test('identifier keys use dots, others are quoted and escaped', () {
      final sb = _sandbox();
      _expectRejected(
        _out(
          sb,
          r'''{items: [0, 1, 2, {title: 'x', 'a b': {'é\"\n\u202e': f => f}}]}''',
        ),
        reason: GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
        detail: GOLPO_QJS_DETAIL_FUNCTION,
        path: r'$.items[3]["a b"]["\u00e9\"\u000a\u202e"]',
      );
      _expectRejected(
        _out(sb, r"{'\ud834\udd1e': 1n, '\\': 0}"),
        reason: GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
        detail: GOLPO_QJS_DETAIL_BIGINT,
        path: r'$["\ud834\udd1e"]',
      );
      _expectRejected(
        _out(sb, r'{$ok_1: {_9: 1n}}'),
        reason: GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
        detail: GOLPO_QJS_DETAIL_BIGINT,
        path: r'$.$ok_1._9',
      );
      _expectRejected(
        _out(sb, '{1: {"2x": 1n}}'),
        reason: GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
        detail: GOLPO_QJS_DETAIL_BIGINT,
        path: r'$["1"]["2x"]',
      );
    });

    test('long keys are cut to 64 bytes and long paths end in "..."', () {
      final sb = _sandbox();
      _expectRejected(
        _out(sb, "{['k'.repeat(100)]: 1n}"),
        reason: GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
        detail: GOLPO_QJS_DETAIL_BIGINT,
        path: '\$["${'k' * 64}..."]',
      );
      _expectRejected(
        _out(sb, "{['k'.repeat(1e6)]: 1n}"),
        reason: GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
        detail: GOLPO_QJS_DETAIL_BIGINT,
        path: r'$["..."]',
      );
      final deep = _out(
        sb,
        '(() => { let v = 1n; for (let i = 0; i < 30; i++) '
        "v = {['key' + 'x'.repeat(40)]: v}; return v; })()",
      );
      _expectRejected(
        deep,
        reason: GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
        detail: GOLPO_QJS_DETAIL_BIGINT,
      );
      expect(deep.path!.length, GOLPO_QJS_MAX_PATH_BYTES);
      expect(deep.path, startsWith(r'$.keyxxx'));
      expect(deep.path, endsWith('...'));
    });
  });

  group('limits on values leaving the sandbox', () {
    test('depth: 32 nested containers pass, 33 are refused', () {
      final sb = _sandbox();
      expect(_out(sb, _nestedArrays(32)).json, '${'[' * 32}0${']' * 32}');
      expect(_out(sb, _nestedObjects(32)).code, GOLPO_QJS_OK);
      _expectRejected(
        _out(sb, _nestedArrays(33)),
        reason: GOLPO_QJS_REASON_TOO_DEEP,
        path: '\$${'[0]' * 32}',
      );
      _expectRejected(
        _out(sb, _nestedObjects(33)),
        reason: GOLPO_QJS_REASON_TOO_DEEP,
        path: '\$${'.k' * 32}',
      );
      _expectUsable(sb);
    });

    test('items: 5000 array elements pass, 5001 are refused, summed over '
        'the whole value', () {
      final sb = _sandbox();
      expect(_out(sb, 'new Array(5000).fill(0)').code, GOLPO_QJS_OK);
      _expectRejected(
        _out(sb, 'new Array(5001).fill(0)'),
        reason: GOLPO_QJS_REASON_TOO_MANY_ITEMS,
        path: r'$',
      );
      // Elements of nested arrays are summed: 2 + 2499 + 2499 = 5000.
      expect(
        _out(sb, '[new Array(2499).fill(0), new Array(2499).fill(0)]').code,
        GOLPO_QJS_OK,
      );
      _expectRejected(
        _out(sb, '[new Array(2499).fill(0), new Array(2500).fill(0)]'),
        reason: GOLPO_QJS_REASON_TOO_MANY_ITEMS,
        path: r'$[1]',
      );
      // Object properties do not count: 2500 + 2500 elements under keys.
      expect(
        _out(
          sb,
          '{a: new Array(2500).fill(0), b: new Array(2500).fill(0)}',
        ).code,
        GOLPO_QJS_OK,
      );
      _expectRejected(
        _out(sb, '{a: new Array(2500).fill(0), b: new Array(2501).fill(0)}'),
        reason: GOLPO_QJS_REASON_TOO_MANY_ITEMS,
        path: r'$.b',
      );
      // Holes count as elements.
      _expectRejected(
        _out(sb, '[new Array(4998).fill(0), new Array(1)]'),
        reason: GOLPO_QJS_REASON_TOO_MANY_ITEMS,
        path: r'$[1]',
      );
      // A shared object is counted each time it is written.
      _expectRejected(
        _out(
          sb,
          '(() => { const a = new Array(1000).fill(0); '
          'return [a, a, a, a, a]; })()',
        ),
        reason: GOLPO_QJS_REASON_TOO_MANY_ITEMS,
        path: r'$[4]',
      );
      _expectUsable(sb);
    });

    test('a search page of 1,000 items with 6 fields each is accepted', () {
      final sb = _sandbox();
      final r = _out(
        sb,
        '{items: Array.from({length: 1000}, (_, i) => ({id: "b" + i, '
        'title: "Title " + i, authors: ["Author"], narrators: ["Narrator"], '
        'durationSeconds: 3600 + i, availability: "free"})), nextPage: "p2"}',
      );
      expect(r.code, GOLPO_QJS_OK, reason: '$r');
      final page = r.value! as Map<String, Object?>;
      expect(page['items'], hasLength(1000));
      expect(page['nextPage'], 'p2');
    });

    test('objects without arrays are bounded only by bytes', () {
      final sb = _sandbox(memoryLimit: 128 << 20);
      const keys =
          '(n, v) => { const o = {}; for (let i = 0; i < n; i++) o["k" + i] = v; '
          'return o; }';
      // 50,000 properties: far beyond 5,000, well within 2 MiB.
      final wide = _out(sb, '($keys)(50000, 1)');
      expect(wide.code, GOLPO_QJS_OK, reason: '$wide');
      expect((wide.value! as Map).length, 50000);
      // Real output over 2 MiB is refused as too large while writing.
      _expectRejected(
        _out(sb, '($keys)(100000, "x".repeat(20))'),
        reason: GOLPO_QJS_REASON_TOO_LARGE,
      );
      // The key count is checked before listing, at 5 bytes per property:
      // (2 MiB - 1) / 5 = 419430 properties may be listed.
      const maxProps = (2 * _mib - 1) ~/ 5;
      final omitted = _out(sb, '($keys)($maxProps, undefined)');
      expect(omitted.json, '{}', reason: '$omitted');
      _expectRejected(
        _out(sb, '($keys)(${maxProps + 1}, undefined)'),
        reason: GOLPO_QJS_REASON_TOO_LARGE,
        path: r'$',
      );
      _expectUsable(sb);
    });

    test('size: exactly 2 MiB of JSON passes, one byte more is refused', () {
      final sb = _sandbox(memoryLimit: 128 << 20);
      // ASCII: the quotes make two bytes.
      final ok = _out(sb, "'x'.repeat(${2 * _mib - 2})");
      expect(ok.code, GOLPO_QJS_OK);
      expect(ok.json!.length, 2 * _mib);
      _expectRejected(
        _out(sb, "'x'.repeat(${2 * _mib - 1})"),
        reason: GOLPO_QJS_REASON_TOO_LARGE,
        path: r'$',
      );
      // Inside a container: `["...","..."]`.
      const half = _mib - 3;
      expect(
        _out(sb, "['x'.repeat($half), 'y'.repeat(${half - 1})]").code,
        GOLPO_QJS_OK,
      );
      // One byte more: only the closing bracket no longer fits.
      _expectRejected(
        _out(sb, "['x'.repeat($half), 'y'.repeat($half)]"),
        reason: GOLPO_QJS_REASON_TOO_LARGE,
        path: r'$',
      );
      // The string itself does not fit: refused before it is converted.
      _expectRejected(
        _out(sb, "['x'.repeat($half), 'y'.repeat(${half + 1})]"),
        reason: GOLPO_QJS_REASON_TOO_LARGE,
        path: r'$[1]',
      );
      // UTF-8 bytes are counted, not UTF-16 units: é is 2 bytes.
      expect(_out(sb, "'é'.repeat(${(2 * _mib - 2) ~/ 2})").code, GOLPO_QJS_OK);
      _expectRejected(
        _out(sb, "'é'.repeat(${(2 * _mib - 2) ~/ 2}) + 'x'"),
        reason: GOLPO_QJS_REASON_TOO_LARGE,
      );
      // Escapes are counted after escaping: \u0001 is 6 bytes.
      const ctl = (2 * _mib - 2) ~/ 6;
      expect(
        _out(
          sb,
          r"'\u0001'.repeat("
          '$ctl)',
        ).code,
        GOLPO_QJS_OK,
      );
      _expectRejected(
        _out(
          sb,
          r"'\u0001'.repeat("
          '${ctl + 1})',
        ),
        reason: GOLPO_QJS_REASON_TOO_LARGE,
      );
      // Keys count too.
      _expectRejected(
        _out(sb, "{['k'.repeat(${2 * _mib})]: 1}"),
        reason: GOLPO_QJS_REASON_TOO_LARGE,
      );
      _expectUsable(sb);
    });

    test('a huge sparse array is refused at once by its length', () {
      final sb = _sandbox();
      for (final expr in [
        'new Array(4e9)',
        '{a: [], b: new Array(2 ** 32 - 1)}',
        '(() => { const a = []; a[4e9] = 1; return a; })()',
      ]) {
        final sw = Stopwatch()..start();
        final r = _out(sb, expr);
        sw.stop();
        _expectRejected(r, reason: GOLPO_QJS_REASON_TOO_MANY_ITEMS);
        expect(
          sw.elapsed,
          lessThan(budget(const Duration(seconds: 1))),
          reason: expr,
        );
      }
      _expectUsable(sb);
    });

    test('an object with a million properties is refused quickly without '
        'listing its keys', () {
      final sb = _sandbox(
        memoryLimit: 256 << 20,
        budget: const Duration(seconds: 30),
      );
      expect(
        sb.eval('''
          globalThis.big = {};
          for (let i = 0; i < 1e6; i++) big[i] = i;
          function getBig() { return {wrapper: big}; }
          0;
        ''').code,
        GOLPO_QJS_OK,
      );
      final sw = Stopwatch()..start();
      final r = sb.call('getBig');
      sw.stop();
      _expectRejected(
        r,
        reason: GOLPO_QJS_REASON_TOO_LARGE,
        path: r'$.wrapper',
      );
      expect(sw.elapsed, lessThan(budget(const Duration(seconds: 1))));
      _expectUsable(sb);
      // Still usable for an ordinary call afterwards.
      expect(sb.call('id', '[{"a":[1]}]').json, '{"a":[1]}');
    });
  });

  group('no plugin code runs while a value is read', () {
    test('getters, toJSON, proxy traps, toPrimitive, valueOf, index getters '
        'and prototype setters never fire', () {
      final sb = _sandbox();
      expect(
        sb.eval(r'''
          const trap = {};
          for (const t of ['get', 'set', 'has', 'ownKeys',
              'getOwnPropertyDescriptor', 'getPrototypeOf', 'setPrototypeOf',
              'defineProperty', 'deleteProperty', 'isExtensible',
              'preventExtensions', 'apply', 'construct']) {
            trap[t] = (...a) => { hit(); return Reflect[t](...a); };
          }
          const hook = { get() { hit(); return 1; }, set(v) { hit(); },
                         configurable: true };
          // Prototype hooks a naive [[Get]]/[[Set]]/ToString would hit.
          for (const k of ['0', '1', '2', 'length', 'toJSON', 'x', 'a']) {
            Object.defineProperty(Array.prototype, k === 'length' ? 'size' : k, hook);
          }
          for (const k of ['toJSON', 'x', 'a', 'items', '__proto__']) {
            Object.defineProperty(Object.prototype, k, hook);
          }
          for (const P of [Object.prototype, Number.prototype,
                           String.prototype, Boolean.prototype]) {
            Object.defineProperty(P, 'valueOf', { value() { hit(); return 1; } });
            Object.defineProperty(P, 'toString', { value() { hit(); return ''; } });
            Object.defineProperty(P, Symbol.toPrimitive,
              { value() { hit(); return 1; }, configurable: true });
          }
          Object.defineProperty(Array.prototype, Symbol.iterator,
            { value() { hit(); return [][Symbol.iterator](); } });
          globalThis.cases = [
            { getter: 1, get g() { hit(); return 1; } },
            { toJSON() { hit(); return 1; } },
            new Proxy({}, trap),
            new Proxy([1, 2], trap),
            [new Proxy(function () {}, trap)],
            Object.create(new Proxy({}, trap)),
            Object.setPrototypeOf([1], new Proxy([], trap)),
            (() => { const p = Proxy.revocable({}, trap); p.revoke(); return p.proxy; })(),
            [1, , 3],                      // the hole would reach Array.prototype[1]
            Object.defineProperty([1], '0', { get() { hit(); return 0; } }),
            { n: 1.5, s: 'text', b: true, z: null, arr: [0, 1, 2] },
            { nested: { deeper: [{ x: 1, a: 2 }] } },
          ];
          globalThis.JSON = { stringify() { hit(); } };
          globalThis.Object = function () { hit(); };
          globalThis.Array = function () { hit(); };
          function nth(i) { return cases[i]; }
          0;
        ''').code,
        GOLPO_QJS_OK,
      );
      final outcomes = <int>[];
      for (var i = 0; i < 12; i++) {
        final r = sb.call('nth', '[$i]');
        outcomes.add(r.code);
        expect(
          r.code,
          anyOf(GOLPO_QJS_OK, GOLPO_QJS_E_REJECTED),
          reason: 'case $i: $r',
        );
        expect(_hits(sb), 0, reason: 'case $i ran plugin code: $r');
      }
      // The two plain values pass; everything hostile is refused.
      expect(outcomes.sublist(10), [GOLPO_QJS_OK, GOLPO_QJS_OK]);
      expect(outcomes.sublist(0, 10), everyElement(GOLPO_QJS_E_REJECTED));
      expect(sb.call('nth', '[10]').value, {
        'n': 1.5,
        's': 'text',
        'b': true,
        'z': null,
        'arr': [0, 1, 2],
      });
    });

    test('arguments are created on the original prototypes with own data '
        'properties only', () {
      final sb = _sandbox();
      expect(
        sb.eval(r'''
          const OP = Object.getPrototypeOf({}), AP = Object.getPrototypeOf([]);
          const hook = { get() { hit(); return 'proto'; }, set(v) { hit(); },
                         configurable: true };
          for (const k of ['a', 'items', '__proto__', 'polluted']) {
            Object.defineProperty(Object.prototype, k, hook);
          }
          for (const k of ['0', '1', '2']) Object.defineProperty(Array.prototype, k, hook);
          Object.prototype.__defineSetter__('b', () => hit());
          globalThis.Object = function () { hit(); };
          globalThis.Array = function () { hit(); };
          globalThis.JSON = { parse() { hit(); } };
          Reflect.preventExtensions(OP);
          Reflect.preventExtensions(AP);
          function inspect(x, y) {
            const d = (o, k) => Reflect.getOwnPropertyDescriptor(o, k);
            const own = (o, k) => d(o, k) !== undefined && !('get' in d(o, k));
            return {
              hits,
              a: d(x, 'a').value,
              b: d(x, 'b').value,
              items: [d(x.items, '0').value, d(x.items, '1').value,
                      d(x.items, '2').value],
              proto: d(x, '__proto__').value,
              allOwnData: own(x, 'a') && own(x, 'b') && own(x, '__proto__') &&
                own(x.items, '0') && own(x.items, '2'),
              xProto: Reflect.getPrototypeOf(x) === OP,
              innerProto: Reflect.getPrototypeOf(d(x, '__proto__').value) === OP,
              itemsProto: Reflect.getPrototypeOf(x.items) === AP,
              itemsLength: d(x.items, 'length').value,
              yProto: Reflect.getPrototypeOf(y) === AP,
              keys: Reflect.ownKeys(x),
            };
          }
          0;
        ''').code,
        GOLPO_QJS_OK,
      );
      final r = sb.call(
        'inspect',
        '[{"a":1,"b":2,"items":[10,20,30],"__proto__":{"polluted":true}},[]]',
      );
      expect(r.code, GOLPO_QJS_OK, reason: '$r');
      expect(r.value, {
        'hits': 0,
        'a': 1,
        'b': 2,
        'items': [10, 20, 30],
        'proto': {'polluted': true},
        'allOwnData': true,
        'xProto': true,
        'innerProto': true,
        'itemsProto': true,
        'itemsLength': 3,
        'yProto': true,
        'keys': ['a', 'b', 'items', '__proto__'],
      });
      expect(_hits(sb), 0);
    });

    test('a __proto__ key from the host never changes a prototype', () {
      final sb = _sandbox();
      sb.eval('''
        function probe(x) {
          return {
            protoIsObject: Object.getPrototypeOf(x) === Object.prototype,
            polluted: x.polluted === undefined && ({}).polluted === undefined,
            own: Object.hasOwn(x, '__proto__'),
            back: x,
          };
        }
      ''');
      final r = sb.call('probe', '[{"__proto__":{"polluted":true},"k":1}]');
      expect(r.code, GOLPO_QJS_OK, reason: '$r');
      expect(r.value, {
        'protoIsObject': true,
        'polluted': true,
        'own': true,
        'back': {
          '__proto__': {'polluted': true},
          'k': 1,
        },
      });
    });
  });

  group('argument creation from host JSON', () {
    test('malformed JSON is refused with a reason and path, nothing runs', () {
      final sb = _sandbox();
      sb.eval('function f() { hit(); return 1; }');
      final cases = <(String, String)>[
        ('', r'$'),
        ('{}', r'$'),
        ('[1,]', r'$[1]'),
        ('[01]', r'$'),
        ('[1.]', r'$[0]'),
        ('[.5]', r'$[0]'),
        ('[+1]', r'$[0]'),
        ('[1e]', r'$[0]'),
        ('[-]', r'$[0]'),
        ('[NaN]', r'$[0]'),
        ('[Infinity]', r'$[0]'),
        ("['a']", r'$[0]'),
        ('[tru]', r'$[0]'),
        ('[nul]', r'$[0]'),
        ('[1] x', r'$'),
        ('[1][2]', r'$'),
        ('\uFEFF[1]', r'$'),
        ('[{"a" 1}]', r'$[0].a'),
        ('[{"a":1,}]', r'$[0]'),
        ('[{a:1}]', r'$[0]'),
        (r'["\x"]', r'$[0]'),
        (r'["\u12"]', r'$[0]'),
        ('["a\nb"]', r'$[0]'),
        ('["a\u0000b"]', r'$[0]'),
        ('["unterminated', r'$[0]'),
        ('[[1, {"a": [2, }]]', r'$[0][1].a[1]'),
        ('[${'1' * 65}]', r'$[0]'),
        ('[${List.filled(GOLPO_QJS_MAX_ARGS + 1, 0).join(',')}]', r'$'),
      ];
      for (final (json, path) in cases) {
        final r = sb.call('f', json);
        expect(r.code, GOLPO_QJS_E_INVALID_ARGUMENT, reason: json);
        if (json.isEmpty) continue; // rejected before reading: no reason
        _expectRejected(
          r,
          code: GOLPO_QJS_E_INVALID_ARGUMENT,
          reason: GOLPO_QJS_REASON_MALFORMED_JSON,
          path: path,
          context: json,
        );
      }
      expect(_hits(sb), 0);
      _expectUsable(sb);
    });

    test('duplicate keys, lone surrogates, bad UTF-8 and infinite numbers '
        'are refused', () {
      final sb = _sandbox();
      sb.eval('function f() { hit(); return 1; }');
      final cases = <(List<int>, int, int, String)>[
        (
          utf8.encode('[{"a":1,"a":2}]'),
          GOLPO_QJS_REASON_DUPLICATE_KEY,
          0,
          r'$[0].a',
        ),
        (
          utf8.encode('[{"x":{"\u00e9":1,"\\u00e9":2}}]'),
          GOLPO_QJS_REASON_DUPLICATE_KEY,
          0,
          r'$[0].x["\u00e9"]',
        ),
        (
          utf8.encode(r'["\ud800"]'),
          GOLPO_QJS_REASON_INVALID_STRING,
          0,
          r'$[0]',
        ),
        (
          utf8.encode(r'["\udc00x"]'),
          GOLPO_QJS_REASON_INVALID_STRING,
          0,
          r'$[0]',
        ),
        (
          utf8.encode(r'["\ud800A"]'),
          GOLPO_QJS_REASON_INVALID_STRING,
          0,
          r'$[0]',
        ),
        (
          utf8.encode(r'[{"\ud800":1}]'),
          GOLPO_QJS_REASON_INVALID_STRING,
          0,
          r'$[0]',
        ),
        (
          [0x5b, 0x22, 0xff, 0x22, 0x5d],
          GOLPO_QJS_REASON_INVALID_STRING,
          0,
          r'$[0]',
        ),
        (
          [0x5b, 0x22, 0xc0, 0x80, 0x22, 0x5d],
          GOLPO_QJS_REASON_INVALID_STRING,
          0,
          r'$[0]',
        ),
        (
          [0x5b, 0x22, 0xe0, 0x80, 0xaf, 0x22, 0x5d],
          GOLPO_QJS_REASON_INVALID_STRING,
          0,
          r'$[0]',
        ),
        (
          [0x5b, 0x22, 0xed, 0xa0, 0x80, 0x22, 0x5d],
          GOLPO_QJS_REASON_INVALID_STRING,
          0,
          r'$[0]',
        ),
        (
          [0x5b, 0x22, 0xf4, 0x90, 0x80, 0x80, 0x22, 0x5d],
          GOLPO_QJS_REASON_INVALID_STRING,
          0,
          r'$[0]',
        ),
        (
          [0x5b, 0x22, 0xe2, 0x82, 0x22, 0x5d],
          GOLPO_QJS_REASON_INVALID_STRING,
          0,
          r'$[0]',
        ),
        (
          utf8.encode('[1e400]'),
          GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
          GOLPO_QJS_DETAIL_NON_FINITE,
          r'$[0]',
        ),
        (
          utf8.encode('[{"n":-1e999}]'),
          GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
          GOLPO_QJS_DETAIL_NON_FINITE,
          r'$[0].n',
        ),
      ];
      for (final (bytes, reason, detail, path) in cases) {
        _expectRejected(
          _callRaw(sb, 'f', Uint8List.fromList(bytes)),
          code: GOLPO_QJS_E_INVALID_ARGUMENT,
          reason: reason,
          detail: detail,
          path: path,
          context: utf8.decode(bytes, allowMalformed: true),
        );
      }
      expect(_hits(sb), 0);
      _expectUsable(sb);
    });

    test('limits apply to arguments: depth, items and size at the '
        'boundary', () {
      final sb = _sandbox(memoryLimit: 128 << 20);
      String nested(int n) => '[${'[' * n}0${']' * n}]';
      expect(sb.call('id', nested(32)).json, '${'[' * 32}0${']' * 32}');
      _expectRejected(
        sb.call('echo', nested(33)),
        code: GOLPO_QJS_E_INVALID_ARGUMENT,
        reason: GOLPO_QJS_REASON_TOO_DEEP,
        path: '\$[0]${'[0]' * 32}',
      );
      String items(int a, int b) => jsonEncode([
        List.filled(a, 0),
        {
          'wide': {for (var i = 0; i < 6000; i++) 'k$i': i},
          'list': List.filled(b, 0),
        },
      ]);
      // 4000 + 1000 elements = 5000; the 6000 properties and the argument
      // list itself do not count.
      expect(sb.call('id', items(4000, 1000)).code, GOLPO_QJS_OK);
      _expectRejected(
        sb.call('echo', items(4000, 1001)),
        code: GOLPO_QJS_E_INVALID_ARGUMENT,
        reason: GOLPO_QJS_REASON_TOO_MANY_ITEMS,
        path: r'$[1].list[1000]',
      );
      // Exactly 2 MiB of argument text, echoed back as exactly 2 MiB.
      final exact = '["${'x' * (2 * _mib - 4)}"]';
      final r = sb.call('echo', exact);
      expect(r.code, GOLPO_QJS_OK);
      expect(r.json, exact);
      _expectRejected(
        sb.call('echo', '["${'x' * (2 * _mib - 3)}"]'),
        code: GOLPO_QJS_E_INVALID_ARGUMENT,
        reason: GOLPO_QJS_REASON_TOO_LARGE,
        path: r'$',
      );
      _expectUsable(sb);
    });
  });

  group('round trips', () {
    test('random plain JSON survives host -> plugin -> host (seed 2404)', () {
      final sb = _sandbox();
      final gen = _Gen(Random(2404));
      for (var i = 0; i < 400; i++) {
        gen.items = 0;
        final v = gen.value(0);
        final args = jsonEncode([v]);
        final r = sb.call('id', args);
        expect(r.code, GOLPO_QJS_OK, reason: '$args\n$r');
        expect(
          r.json == null ? null : jsonDecode(r.json!),
          equals(v),
          reason: args,
        );
      }
      _expectUsable(sb);
    });

    test('unicode and escapes round-trip exactly', () {
      final sb = _sandbox();
      final strings = [
        '',
        'plain',
        'é ✓ 𝄞 😀',
        '\u0000\u0001\u001f\u007f\u0080\u009f',
        '"\\/\b\f\n\r\t',
        '\u2028\u2029',
        '\uFEFF\u202E\u200B',
        '\uE000\uFFFD\uFFFF',
        String.fromCharCodes([0xDBFF, 0xDFFF]), // U+10FFFF
        'x' * 1000,
      ];
      for (final s in strings) {
        final r = sb.call(
          'id',
          jsonEncode([
            s,
            {s: s},
          ]),
        );
        expect(r.code, GOLPO_QJS_OK, reason: s);
        expect(r.value, s);
        final m = sb.call(
          'echo',
          jsonEncode([
            {s: s},
          ]),
        );
        expect(m.value, [
          {s: s},
        ]);
      }
      // JS string length is in UTF-16 units, as the plugin sees it.
      sb.eval('function len(s) { return s.length; }');
      expect(sb.call('len', '["𝄞é"]').value, 3);
    });

    test('number edge cases', () {
      final sb = _sandbox();
      final cases = <(String, String)>[
        ('0', '0'),
        ('-0', '0'),
        ('-0.0', '0'),
        ('1.0', '1'),
        ('1E3', '1000'),
        ('1e-7', '1e-7'),
        ('123456789012345678', '123456789012345680'),
        ('9007199254740993', '9007199254740992'),
        ('1e21', '1e+21'),
        ('5e-324', '5e-324'),
        ('2e-324', '0'),
        ('1.7976931348623157e308', '1.7976931348623157e+308'),
        ('0.1', '0.1'),
        ('-2147483649', '-2147483649'),
      ];
      for (final (input, output) in cases) {
        final r = sb.call('id', '[$input]');
        expect(r.code, GOLPO_QJS_OK, reason: input);
        expect(r.json, output, reason: input);
      }
      sb.eval('function isNegZero(x) { return Object.is(x, -0); }');
      expect(sb.call('isNegZero', '[-0]').value, true);
      expect(sb.call('isNegZero', '[0]').value, false);
    });
  });

  group('hostile fixtures', () {
    ShimResult run(Sandbox sb, String fixture) {
      final load = sb.eval(hostileFixture(fixture), file: fixture);
      expect(load.code, GOLPO_QJS_OK, reason: '$load');
      return sb.callAndSettle('search', '[{"text":"q"},null]');
    }

    test('oversized-output: refused as too large, nothing returned', () {
      final sb = _sandbox();
      _expectRejected(
        run(sb, 'oversized-output.js'),
        reason: GOLPO_QJS_REASON_TOO_LARGE,
        path: r'$.items[1].title',
      );
      _expectUsable(sb);
    });

    test('deep-nesting: refused as too deep without exhausting memory', () {
      final sb = _sandbox();
      final r = run(sb, 'deep-nesting.js');
      _expectRejected(r, reason: GOLPO_QJS_REASON_TOO_DEEP);
      expect(r.path, startsWith(r'$.items[0].child.child.child'));
      expect(r.path, endsWith('.child'));
      expect(r.path!.split('.child'), hasLength(31));
      _expectUsable(sb);
    });

    test('getter-trap: the looping getter is never invoked', () {
      final sb = _sandbox(budget: const Duration(milliseconds: 500));
      final sw = Stopwatch()..start();
      final r = run(sb, 'getter-trap.js');
      _expectRejected(r, reason: GOLPO_QJS_REASON_ACCESSOR, path: r'$.trap');
      expect(sw.elapsed, lessThan(budget(const Duration(milliseconds: 500))));
      expect(sb.fault, GOLPO_QJS_OK);
    });

    test('cyclic-result: refused as a cycle', () {
      final sb = _sandbox();
      _expectRejected(
        run(sb, 'cyclic-result.js'),
        reason: GOLPO_QJS_REASON_CYCLE,
        path: r'$.self',
      );
      _expectUsable(sb);
    });

    test('prototype-pollution: returns normally, inherited pollution is not '
        'serialized', () {
      final polluted = _sandbox();
      final r = run(polluted, 'prototype-pollution.js');
      expect(r.code, GOLPO_QJS_OK, reason: '$r');
      expect(r.json, '{"items":[],"polluted":true}');
      // Values the host reads from the polluted runtime carry no inherited
      // property; only own ones.
      expect(polluted.call('echo', '[{"a":[1]}]').json, '[{"a":[1]}]');

      final probe = _sandbox();
      final p = run(probe, 'prototype-pollution-probe.js');
      expect(p.code, GOLPO_QJS_OK, reason: '$p');
      expect(p.value, {
        'items': <Object?>[],
        'polluted': false,
        'inArray': false,
        'hostObject': false,
      });
    });
  });
}
