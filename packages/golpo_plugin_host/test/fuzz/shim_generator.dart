/// Seeded generators of JavaScript programs for `shim_fuzz_test.dart`
/// (add-plugin-runtime task 2.15): small grammars aimed at the surface of the
/// sandbox shim, and damage of valid programs at token and byte level.
///
/// Everything here is built from a [Rng] that was made from one seed, so a
/// seed replays a program exactly. A generated [Plan] says, besides the
/// source, what the documented rules CERTAINLY say about it ([Expect]):
///
/// * [ExpectValue]: the call returns exactly this data (it is built with a
///   Dart twin of the JavaScript value, so a wrong acceptance is found too);
/// * [ExpectReject]: the value is refused with this reason (and detail when
///   the header names one), nothing was run while it was read, the runtime
///   stays usable;
/// * [ExpectThrow]: the call throws; the runtime stays usable;
/// * [ExpectFault]: a limit fault of exactly this kind;
/// * [ExpectOpen]: nothing is certain, only the invariants are checked.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:golpo_plugin_host/src/native/quickjs_bindings.dart';

import '../native/builtin_sweep_cases.dart';
import 'package_mutators.dart' show Rng;

// ---------------------------------------------------------------- expectations

sealed class Expect {
  const Expect();
}

final class ExpectValue extends Expect {
  const ExpectValue(this.value);
  final Object? value;
}

final class ExpectReject extends Expect {
  const ExpectReject(this.reason, [this.detail]);

  /// A `GOLPO_QJS_REASON_*`; null: refused, any reason.
  final int? reason;
  final int? detail;
}

final class ExpectThrow extends Expect {
  const ExpectThrow({this.name, this.message, this.pluginError = false});
  final String? name;
  final String? message;
  final bool pluginError;
}

final class ExpectFault extends Expect {
  const ExpectFault(this.code);

  /// `GOLPO_QJS_E_CPU_BUDGET`, `_MEMORY` or `_STACK`.
  final int code;
}

final class ExpectOpen extends Expect {
  const ExpectOpen();
}

/// How the host answers the requests a program makes.
enum HostPolicy {
  /// Never asked (the program makes no host call).
  none,

  /// Each request is answered with `{"echo": args}` at once.
  echo,

  /// Answered in the reverse order of arrival, after all arrived.
  reversed,

  /// Each answer is a seeded choice: value, error, invalid JSON, late,
  /// never.
  mixed,

  /// Never answered (the call ends as soon as nothing can run).
  never,

  /// Every request is rejected with `network` / `offline`.
  error,
}

/// The generated kinds. The name is what the outcome tables print.
enum Kind {
  pure,
  boundary,
  refused,
  hidden,
  thrown,
  cpu,
  memory,
  stack,
  promise,
  host,
  open,
  builtin,
  damagedToken,
  damagedByte,
}

/// One generated case: the program and what it must do.
class Plan {
  Plan(this.kind, this.source, this.expect, {this.label = ''});

  final Kind kind;
  String source;
  final Expect expect;

  /// What the generator built, for the tables ("cyclic", "deep-33", ...).
  final String label;

  /// Arguments of the first call (a JSON array), and of later ones.
  String argsJson = '[]';
  HostPolicy host = HostPolicy.none;

  /// Whether the source was damaged (a syntax error is then fine).
  bool damaged = false;

  /// Whether the program may be run in sloppy mode too.
  bool sloppyOk = false;

  /// Bytes of the source when it was damaged at byte level.
  Uint8List? rawBytes;

  /// Needs a roomy heap (big values).
  bool roomy = false;

  /// Extra properties: the CPU budget the plan wants (ms), the heap (MiB),
  /// the stack (KiB); the driver applies its own defaults when null.
  int? cpuMs;
  int? heapMiB;
  int? stackKiB;

  Uint8List get bytes => rawBytes ?? Uint8List.fromList(utf8.encode(source));
}

// ------------------------------------------------------------------ prelude

/// Helpers every program starts with (also part of what is replayed).
const String prelude = r'''
var __hits = 0;
function __deep(n, arr) { var o = arr ? [] : {}; for (var i = 0; i < n; i++) o = arr ? [o] : { a: o }; return o; }
function __wide(n, v) { var a = []; for (var i = 0; i < n; i++) a.push(v); return a; }
function __cyc() { var o = {}; o.self = o; return o; }
function __cycArr() { var a = [1]; a.push(a); return a; }
function __rec(n) { return n === 0 ? 0 : 1 + __rec(n - 1); }
function __spin(n) { var s = 0; for (var i = 0; i < n; i++) s = (s + i) | 0; return s; }
function __grow() { var a = []; for (;;) a.push(new Array(256).fill(1.5)); }
function __growStr() { var s = 'ab'; for (;;) s += s; }
''';

/// The entry points every program defines (the worker requires `search` and
/// `getDetails` of a search plugin).
String entryPoints(String searchBody, [String detailsBody = 'return null;']) =>
    'function search(q) { $searchBody }\n'
    'function getDetails(id) { $detailsBody }\n';

// -------------------------------------------------------------- safe values

/// A JavaScript expression with its Dart twin.
class Safe {
  const Safe(this.js, this.value);
  final String js;
  final Object? value;
}

const _keys = [
  'a',
  'b',
  'id',
  'title',
  'items',
  '',
  ' ',
  'a b',
  'constructor',
  'toString',
  'valueOf',
  'hasOwnProperty',
  'length',
  'prototype',
  'then',
  'toJSON',
  '0',
  '1',
  '7',
  '-1',
  '1.5',
  'é',
  '日本',
  '😀',
  'k\u0000k',
  '"',
  '\\',
  'x'
      '\n'
      'y',
];

const _strings = [
  '',
  'a',
  'hello world',
  'é',
  '€uro',
  '😀',
  'a😀b',
  '日本語',
  'quote " and \\ backslash',
  'line\nbreak\ttab',
  'nul\u0000char',
  '\u2028\u2029',
  '\u007f',
  'ﬀ',
  '<script>',
  '0',
  'null',
  '{"a":1}',
];

const _numbers = <Object>[
  0,
  1,
  -1,
  2,
  42,
  255,
  65536,
  2147483647,
  -2147483648,
  4294967296,
  9007199254740991,
  -9007199254740991,
  0.5,
  -0.25,
  1.5,
  3.14159,
  0.1,
  123456789.125,
  1e21,
  1e-7,
  1e300,
  5e-324,
  1.7976931348623157e308,
];

String _js(Object? v) => jsonEncode(v);

/// A JavaScript expression for a data value and the value itself.
Safe safe(Rng r, int depth) {
  final pick = r.weighted([
    4, // number
    4, // string
    1, // bool
    1, // null
    depth > 0 ? 3 : 0, // array
    depth > 0 ? 4 : 0, // object
    1, // undefined property in an object
    depth > 0 ? 2 : 0, // via JSON.parse
    depth > 0 ? 2 : 0, // via other builders
    depth > 0 ? 1 : 0, // frozen / null prototype / hidden property
  ]);
  switch (pick) {
    case 0:
      final n = r.pick(_numbers);
      return Safe(
        n is double && n == n.truncateToDouble() && n.abs() < 1e15
            ? '${n.toInt()}'
            : '$n',
        n,
      );
    case 1:
      final s = r.chance(0.8) ? r.pick(_strings) : _randomString(r);
      return Safe(_js(s), s);
    case 2:
      final b = r.chance(0.5);
      return Safe('$b', b);
    case 3:
      return const Safe('null', null);
    case 4:
      final items = [for (var i = 0; i < r.n(5); i++) safe(r, depth - 1)];
      if (r.chance(0.15)) {
        // Other own properties of an array are ignored unread.
        return Safe(
          '(function(){var a=[${items.map((e) => e.js).join(',')}];'
          'a.extra=1;Object.defineProperty(a,"g",{get(){__hits++;return 1}});'
          'return a})()',
          [for (final i in items) i.value],
        );
      }
      return Safe('[${items.map((e) => e.js).join(',')}]', [
        for (final i in items) i.value,
      ]);
    case 5:
      return _object(r, depth);
    case 6:
      final inner = safe(r, depth - 1);
      return Safe('{u: undefined, v: ${inner.js}}', {'v': inner.value});
    case 7:
      final inner = safe(r, depth - 1);
      return Safe('JSON.parse(${_js(jsonEncode(inner.value))})', inner.value);
    case 8:
      final inner = _object(r, depth - 1);
      final m = inner.value! as Map<String, Object?>;
      // Object.assign sets `__proto__` instead of defining it.
      final form = m.containsKey('__proto__') ? 1 + r.n(4) : r.n(5);
      final src = inner.js;
      return switch (form) {
        0 => Safe('Object.assign({}, $src)', m),
        1 => Safe('Object.fromEntries(Object.entries($src))', m),
        2 => Safe('{...$src}', m),
        3 => Safe('structuredCloneLike($src)', m),
        _ => Safe('JSON.parse(JSON.stringify($src))', m),
      };
    default:
      final inner = safe(r, depth - 1);
      return switch (r.n(3)) {
        0 => Safe('Object.freeze(${_wrapObj(inner)})', _asObj(inner)),
        1 => Safe(
          '(function(){var o=Object.create(null);o.v=${inner.js};return o})()',
          {'v': inner.value},
        ),
        _ => Safe(
          '(function(){var o={v:${inner.js}};'
          'Object.defineProperty(o,"hidden",{get(){__hits++;return 1},'
          'enumerable:false});return o})()',
          {'v': inner.value},
        ),
      };
  }
}

String _wrapObj(Safe s) => '{v: ${s.js}}';
Object? _asObj(Safe s) => {'v': s.value};

Safe _object(Rng r, int depth) {
  final count = r.n(5);
  final map = <String, Object?>{};
  final parts = <String>[];
  for (var i = 0; i < count; i++) {
    final key = r.chance(0.04) ? '__proto__' : r.pick(_keys);
    if (map.containsKey(key)) continue;
    final v = safe(r, depth - 1);
    map[key] = v.value;
    // A computed key makes `__proto__` an own data property.
    parts.add('[${_js(key)}]: ${v.js}');
  }
  return Safe('{${parts.join(', ')}}', map);
}

String _randomString(Rng r) {
  final n = r.range(0, 40);
  final b = StringBuffer();
  for (var i = 0; i < n; i++) {
    b.writeCharCode(switch (r.n(5)) {
      0 => r.range(0, 0x1f),
      1 => r.range(0x20, 0x7e),
      2 => r.range(0xa0, 0x7ff),
      3 => r.range(0x800, 0xd7ff),
      _ => r.range(0xe000, 0xfffd),
    });
  }
  if (r.chance(0.2)) b.write(String.fromCharCodes([0xd83d, 0xde00]));
  return b.toString();
}

/// `structuredCloneLike` is defined in the prelude of programs that use it.
const String _cloneHelper =
    'function structuredCloneLike(o){var c={};for(var k of Object.keys(o))'
    'Object.defineProperty(c,k,{value:o[k],enumerable:true,writable:true,'
    'configurable:true});return c;}\n';

// ------------------------------------------------------------ refused values

/// A value the structural serializer must refuse, with the reason.
class Refusal {
  const Refusal(this.label, this.js, this.reason, [this.detail]);
  final String label;
  final String js;
  final int? reason;
  final int? detail;
}

const _trap = '__hits++';

final List<Refusal> refusals = [
  const Refusal('cyclic-object', '__cyc()', GOLPO_QJS_REASON_CYCLE),
  const Refusal('cyclic-array', '__cycArr()', GOLPO_QJS_REASON_CYCLE),
  const Refusal(
    'cyclic-long',
    '(function(){var a={};var b={a:a};var c=[b];a.c=c;return a})()',
    GOLPO_QJS_REASON_CYCLE,
  ),
  const Refusal(
    'proxy-object',
    'new Proxy({}, {get(){$_trap},ownKeys(){$_trap;return []},'
        'getPrototypeOf(){$_trap;return null},has(){$_trap},'
        'getOwnPropertyDescriptor(){$_trap}})',
    GOLPO_QJS_REASON_PROXY,
  ),
  const Refusal(
    'proxy-array',
    'new Proxy([1,2], {get(){$_trap},ownKeys(){$_trap;return []}})',
    GOLPO_QJS_REASON_PROXY,
  ),
  const Refusal(
    'proxy-revoked',
    '(function(){var r=Proxy.revocable({}, {get(){$_trap}});r.revoke();'
        'return r.proxy})()',
    GOLPO_QJS_REASON_PROXY,
  ),
  const Refusal(
    'proxy-nested',
    '{ok: [1, {p: new Proxy({}, {get(){$_trap}})}]}',
    GOLPO_QJS_REASON_PROXY,
  ),
  const Refusal(
    'getter',
    '{get a(){$_trap;return 1}}',
    GOLPO_QJS_REASON_ACCESSOR,
  ),
  const Refusal('setter-only', '{set a(v){$_trap}}', GOLPO_QJS_REASON_ACCESSOR),
  const Refusal(
    'getter-nested',
    '[1, {b: {get c(){$_trap;return 3}}}]',
    GOLPO_QJS_REASON_ACCESSOR,
  ),
  const Refusal(
    'getter-throws',
    '{get a(){$_trap;throw new Error("boom")}}',
    GOLPO_QJS_REASON_ACCESSOR,
  ),
  const Refusal(
    'toJSON-own',
    '{toJSON(){$_trap;return 1}}',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
    GOLPO_QJS_DETAIL_FUNCTION,
  ),
  const Refusal(
    'toString-own',
    '{a: 1, toString(){$_trap;throw 1}}',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
    GOLPO_QJS_DETAIL_FUNCTION,
  ),
  const Refusal(
    'valueOf-own',
    '{valueOf(){$_trap;return 1}}',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
    GOLPO_QJS_DETAIL_FUNCTION,
  ),
  const Refusal(
    'toPrimitive-key',
    '{[Symbol.toPrimitive](){$_trap}}',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
  ),
  const Refusal(
    'function',
    '(function(){return 1})',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
    GOLPO_QJS_DETAIL_FUNCTION,
  ),
  const Refusal(
    'arrow-in-array',
    '[1, () => 2]',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
    GOLPO_QJS_DETAIL_FUNCTION,
  ),
  const Refusal(
    'class',
    '(class A {})',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
    GOLPO_QJS_DETAIL_FUNCTION,
  ),
  const Refusal(
    'symbol',
    "Symbol('s')",
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
    GOLPO_QJS_DETAIL_SYMBOL,
  ),
  const Refusal(
    'symbol-key',
    '{[Symbol("k")]: 1}',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
    GOLPO_QJS_DETAIL_SYMBOL_KEY,
  ),
  const Refusal(
    'bigint',
    '10n ** 30n',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
    GOLPO_QJS_DETAIL_BIGINT,
  ),
  const Refusal(
    'bigint-nested',
    '{a: [1n]}',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
    GOLPO_QJS_DETAIL_BIGINT,
  ),
  const Refusal(
    'nan',
    'NaN',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
    GOLPO_QJS_DETAIL_NON_FINITE,
  ),
  const Refusal(
    'infinity',
    '[Infinity]',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
    GOLPO_QJS_DETAIL_NON_FINITE,
  ),
  const Refusal(
    'neg-infinity',
    '{a: -Infinity}',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
    GOLPO_QJS_DETAIL_NON_FINITE,
  ),
  const Refusal(
    'hole',
    '[1, , 3]',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
    GOLPO_QJS_DETAIL_ARRAY_HOLE,
  ),
  const Refusal(
    'new-array-holes',
    'new Array(3)',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
    GOLPO_QJS_DETAIL_ARRAY_HOLE,
  ),
  const Refusal(
    'undefined-element',
    '[1, undefined]',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
    GOLPO_QJS_DETAIL_UNDEFINED,
  ),
  const Refusal(
    'date',
    'new Date(0)',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
    GOLPO_QJS_DETAIL_EXOTIC,
  ),
  const Refusal(
    'regexp',
    '/x/g',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
    GOLPO_QJS_DETAIL_EXOTIC,
  ),
  const Refusal(
    'map',
    'new Map([[1, 2]])',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
    GOLPO_QJS_DETAIL_EXOTIC,
  ),
  const Refusal(
    'set',
    'new Set([1])',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
    GOLPO_QJS_DETAIL_EXOTIC,
  ),
  const Refusal(
    'weakmap',
    'new WeakMap()',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
    GOLPO_QJS_DETAIL_EXOTIC,
  ),
  const Refusal(
    'arraybuffer',
    'new ArrayBuffer(8)',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
    GOLPO_QJS_DETAIL_EXOTIC,
  ),
  const Refusal(
    'typed-array',
    'new Uint8Array([1, 2, 3])',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
    GOLPO_QJS_DETAIL_EXOTIC,
  ),
  const Refusal(
    'float64-array',
    'new Float64Array(2)',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
    GOLPO_QJS_DETAIL_EXOTIC,
  ),
  const Refusal(
    'dataview',
    'new DataView(new ArrayBuffer(4))',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
    GOLPO_QJS_DETAIL_EXOTIC,
  ),
  const Refusal(
    'promise',
    // (A promise returned by the entry point itself is its async result.)
    '[Promise.resolve(1)]',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
    GOLPO_QJS_DETAIL_EXOTIC,
  ),
  const Refusal(
    'error-object',
    'new TypeError("x")',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
    GOLPO_QJS_DETAIL_EXOTIC,
  ),
  const Refusal(
    'boxed-number',
    'new Number(1)',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
  ),
  const Refusal(
    'boxed-string',
    'Object("s")',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
  ),
  const Refusal(
    'boxed-bigint',
    'Object(1n)',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
  ),
  const Refusal(
    'arguments',
    '(function(){return arguments})(1, 2)',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
  ),
  const Refusal(
    'class-instance',
    'new (class A { constructor(){ this.x = 1 } })()',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
    GOLPO_QJS_DETAIL_PROTOTYPE,
  ),
  const Refusal(
    'foreign-prototype',
    'Object.create({inherited: 1})',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
    GOLPO_QJS_DETAIL_PROTOTYPE,
  ),
  const Refusal(
    'array-subclass',
    'new (class B extends Array {})()',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
    GOLPO_QJS_DETAIL_PROTOTYPE,
  ),
  const Refusal(
    'array-with-object-proto',
    'Object.setPrototypeOf([1], {})',
    GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
    GOLPO_QJS_DETAIL_PROTOTYPE,
  ),
  const Refusal(
    'lone-high-surrogate',
    r"'\ud800'",
    GOLPO_QJS_REASON_INVALID_STRING,
  ),
  const Refusal(
    'lone-low-surrogate',
    r"'a\udc00b'",
    GOLPO_QJS_REASON_INVALID_STRING,
  ),
  const Refusal(
    'surrogate-reversed',
    r"'\ude00\ud83d'",
    GOLPO_QJS_REASON_INVALID_STRING,
  ),
  const Refusal(
    'surrogate-from-charcode',
    'String.fromCharCode(0xd83d)',
    GOLPO_QJS_REASON_INVALID_STRING,
  ),
  const Refusal(
    'surrogate-nested',
    r"{a: [{b: '\ud800'}]}",
    GOLPO_QJS_REASON_INVALID_STRING,
  ),
];

/// `js` wrapped in 0 to 3 safe containers (so the refused value is found
/// at a path).
String embed(Rng r, String js) {
  var out = js;
  for (var i = r.n(4); i > 0; i--) {
    out = r.chance(0.5) ? '[${r.chance(0.5) ? '1, ' : ''}$out]' : '{k: $out}';
  }
  return out;
}

// -------------------------------------------------------------------- limits

const maxValueBytes = 2 << 20;
const maxValueDepth = 32;
const maxValueItems = 5000;

// ------------------------------------------------------------------ the plans

/// The shape of a [Rng]-driven case: `fuzzMemoryBytes` and `fuzzStackBytes`
/// are the sandbox limits the driver will create (for programs that aim at
/// them).
Plan generate(Rng r, {required int memoryBytes, required int stackBytes}) {
  final kind =
      Kind.values[r.weighted([
        9, // pure
        3, // boundary
        12, // refused
        5, // hidden
        6, // thrown
        7, // cpu
        7, // memory
        5, // stack
        7, // promise
        9, // host
        22, // open
        12, // builtin
        5, // damaged token
        3, // damaged byte
      ])];
  switch (kind) {
    case Kind.pure:
      return _pure(r);
    case Kind.boundary:
      return _boundary(r);
    case Kind.refused:
      return _refused(r);
    case Kind.hidden:
      return _hidden(r);
    case Kind.thrown:
      return _thrown(r);
    case Kind.cpu:
      return _cpu(r);
    case Kind.memory:
      return _memory(r, memoryBytes);
    case Kind.stack:
      return _stack(r);
    case Kind.promise:
      return _promise(r);
    case Kind.host:
      return _host(r);
    case Kind.open:
      return _open(r, memoryBytes);
    case Kind.builtin:
      return _builtin(r);
    case Kind.damagedToken:
    case Kind.damagedByte:
      final base = switch (r.n(3)) {
        0 => _pure(r),
        1 => _refused(r),
        _ => _open(r, memoryBytes),
      };
      return kind == Kind.damagedToken
          ? damageTokens(r, base)
          : damageBytes(r, base);
  }
}

Plan _pure(Rng r) {
  final v = safe(r, r.range(0, 4));
  final helper = v.js.contains('structuredCloneLike') ? _cloneHelper : '';
  final source =
      '$prelude$helper${entryPoints('return ${v.js};', 'return ${_js(1)};')}';
  final p = Plan(Kind.pure, source, ExpectValue(v.value), label: 'safe-value');
  p.sloppyOk = true;
  p.argsJson = _randomArgs(r);
  return p;
}

String _randomArgs(Rng r) {
  final n = r.pick([0, 0, 1, 1, 2, 3]);
  return jsonEncode([for (var i = 0; i < n; i++) safe(r, 2).value]);
}

Plan _boundary(Rng r) {
  final which = r.n(8);
  String body;
  Expect expect;
  String label;
  switch (which) {
    case 0:
      body = 'return __deep($maxValueDepth - 1, ${r.chance(0.5)});';
      // containers: 31 wrappers + the innermost one = 32.
      expect = ExpectValue(_deepValue(maxValueDepth - 1, false));
      label = 'depth-32';
      // The array form has the same shape with lists.
      if (body.contains('true')) {
        expect = ExpectValue(_deepValue(maxValueDepth - 1, true));
      }
    case 1:
      final arr = r.chance(0.5);
      body = 'return __deep($maxValueDepth, $arr);';
      expect = const ExpectReject(GOLPO_QJS_REASON_TOO_DEEP);
      label = 'depth-33';
    case 2:
      body = 'return __wide($maxValueItems, 0);';
      expect = ExpectValue(List<Object?>.filled(maxValueItems, 0));
      label = 'items-5000';
    case 3:
      body = 'return __wide(${maxValueItems + 1}, 0);';
      expect = const ExpectReject(GOLPO_QJS_REASON_TOO_MANY_ITEMS);
      label = 'items-5001';
    case 4:
      // The outer array's own elements count too: 2 + 2499 + 2499 = 5000.
      body = 'return [__wide(2499, 1), __wide(2499, 2)];';
      expect = ExpectValue([
        List<Object?>.filled(2499, 1),
        List<Object?>.filled(2499, 2),
      ]);
      label = 'items-sum-5000';
    case 5:
      body = 'return [__wide(2500, 1), __wide(2499, 2)];';
      expect = const ExpectReject(GOLPO_QJS_REASON_TOO_MANY_ITEMS);
      label = 'items-sum-5001';
    case 6:
      // 2 bytes of quotes + the characters: exactly the limit.
      final unit = r.pick(['x', 'é', '€', '😀']);
      final bytes = utf8.encode(unit).length;
      final count = (maxValueBytes - 2) ~/ bytes;
      final rest = (maxValueBytes - 2) - count * bytes;
      final text = unit * count + 'y' * rest;
      body = "return ${_js(unit)}.repeat($count) + 'y'.repeat($rest);";
      expect = ExpectValue(text);
      label = 'bytes-2MiB';
    default:
      final unit = r.pick(['x', 'é', '€', '😀']);
      final bytes = utf8.encode(unit).length;
      final count = (maxValueBytes - 2) ~/ bytes;
      final rest = (maxValueBytes - 2) - count * bytes + 1;
      body = "return ${_js(unit)}.repeat($count) + 'y'.repeat($rest);";
      expect = const ExpectReject(GOLPO_QJS_REASON_TOO_LARGE);
      label = 'bytes-2MiB+1';
  }
  final p = Plan(
    Kind.boundary,
    '$prelude${entryPoints(body)}',
    expect,
    label: label,
  )..roomy = true;
  return p;
}

Object? _deepValue(int wrappers, bool arr) {
  Object? o = arr ? <Object?>[] : <String, Object?>{};
  for (var i = 0; i < wrappers; i++) {
    o = arr ? <Object?>[o] : <String, Object?>{'a': o};
  }
  return o;
}

Plan _refused(Rng r) {
  final ref = r.pick(refusals);
  final v = embed(r, ref.js);
  // A property or array element named after the position changes nothing.
  final p = Plan(
    Kind.refused,
    '$prelude${entryPoints('return $v;')}',
    ExpectReject(ref.reason, ref.detail),
    label: ref.label,
  )..sloppyOk = true;
  p.argsJson = _randomArgs(r);
  return p;
}

Plan _hidden(Rng r) {
  // Values that are fine, though they look hostile: nothing may run.
  final forms = <(String, Object?)>[
    ('Object.defineProperty({}, "x", {get(){$_trap}, enumerable: false})', {}),
    (
      'Object.defineProperty({a: 1}, "x", {value: 2, enumerable: false})',
      {'a': 1},
    ),
    (
      '(function(){var a=[1,2];Object.defineProperty(a,"p",'
          '{get(){$_trap}});return a})()',
      [1, 2],
    ),
    ('{a: undefined, b: undefined}', <String, Object?>{}),
    ('undefined', null),
    ('Object.create(null)', <String, Object?>{}),
    ('[1.0, -0, 5e-1, 1e21]', [1, 0, 0.5, 1e21]),
    (
      '(function(){var o={};Object.defineProperty(o,"s",'
          '{get(){$_trap},enumerable:false});o.n=1;return o})()',
      {'n': 1},
    ),
    // Setters and getters planted on the prototypes never run.
    (
      '(function(){Object.defineProperty(Object.prototype,"zz",'
          '{set(v){$_trap},get(){$_trap},configurable:true});return {zz:1}})()',
      {'zz': 1},
    ),
    (
      '(function(){Object.defineProperty(Array.prototype,"0",'
          '{set(v){$_trap},get(){$_trap},configurable:true});return [5]})()',
      [5],
    ),
    (
      '(function(){Object.prototype.toJSON=function(){$_trap;return 1};'
          'return {a:1}})()',
      {'a': 1},
    ),
    (
      '(function(){Array.prototype.toJSON=function(){$_trap;return 1};'
          'return [1]})()',
      [1],
    ),
    ('(function(){var o={};o["__proto__"]=1;return o})()', <String, Object?>{}),
    (
      '(function(){var o={};Object.defineProperty(o,"__proto__",'
          '{value:3,enumerable:true});return o})()',
      {'__proto__': 3},
    ),
    // The same object twice, without a cycle.
    (
      '(function(){var s={a:1};return [s,s,{t:s}]})()',
      [
        {'a': 1},
        {'a': 1},
        {
          't': {'a': 1},
        },
      ],
    ),
  ];
  final f = r.pick(forms);
  final p = Plan(
    Kind.hidden,
    '$prelude${entryPoints('return ${f.$1};')}',
    ExpectValue(f.$2),
    label: 'hidden-or-planted',
  );
  return p;
}

const _errorFactories = [
  ('new Error("m1")', 'Error', 'm1'),
  ('new TypeError("m2")', 'TypeError', 'm2'),
  ('new RangeError("m3")', 'RangeError', 'm3'),
  ('new SyntaxError("m4")', 'SyntaxError', 'm4'),
  ('new ReferenceError("m5")', 'ReferenceError', 'm5'),
  ('new EvalError("m6")', 'EvalError', 'm6'),
  ('new URIError("m7")', 'URIError', 'm7'),
];

Plan _thrown(Rng r) {
  final form = r.n(14);
  String body;
  ExpectThrow expect;
  switch (form) {
    case 0:
      final e = r.pick(_errorFactories);
      body = 'throw ${e.$1};';
      expect = ExpectThrow(name: e.$2, message: e.$3);
    case 1:
      body = 'null.x;';
      expect = const ExpectThrow(name: 'TypeError');
    case 2:
      body = 'return notDefinedAnywhere + 1;';
      expect = const ExpectThrow(name: 'ReferenceError');
    case 3:
      body = 'JSON.parse("{");';
      expect = const ExpectThrow(name: 'SyntaxError');
    case 4:
      body = 'new Array(-1);';
      expect = const ExpectThrow(name: 'RangeError');
    case 5:
      body = 'decodeURIComponent("%");';
      expect = const ExpectThrow(name: 'URIError');
    case 6:
      body = 'throw "text";';
      expect = const ExpectThrow(message: 'text');
    case 7:
      body = 'throw {a: 1, get b(){$_trap}};';
      expect = const ExpectThrow();
    case 8:
      body = 'throw new Proxy({}, {get(){$_trap}, has(){$_trap}});';
      expect = const ExpectThrow();
    case 9:
      body =
          'var e = new Error("kept");'
          'Object.defineProperty(e, "message", {get(){$_trap;return "got"}});'
          'throw e;';
      expect = const ExpectThrow();
    case 10:
      body =
          'class E extends Error { get name(){ $_trap; return "N" } }'
          'throw new E("m");';
      expect = const ExpectThrow();
    case 11:
      body = 'throw new host.PluginError("auth-required", "sign in");';
      expect = const ExpectThrow(pluginError: true, name: 'PluginError');
    case 12:
      body =
          'throw new host.PluginError("rate-limited", "slow", '
          '{retryAfterSeconds: 3});';
      expect = const ExpectThrow(pluginError: true, name: 'PluginError');
    default:
      body = 'return {a: (function(){ throw new Error("in-value") })()};';
      expect = const ExpectThrow(name: 'Error', message: 'in-value');
  }
  final p = Plan(
    Kind.thrown,
    '$prelude${entryPoints(body)}',
    expect,
    label: 'throw-$form',
  )..sloppyOk = true;
  return p;
}

Plan _cpu(Rng r) {
  final forms = <String>[
    'for (;;) {}',
    'while (true) { }',
    'do { } while (1);',
    'for (;;) { try { } catch (e) { } }',
    'try { for (;;) { } } finally { for (;;) { } }',
    'var i = 0; while (true) { i = (i + 1) | 0; }',
    '__spin(1e15);',
    "/(a+)+\$/.test('a'.repeat(60) + '!');",
    "/(x+x+)+y/.test('x'.repeat(80));",
    "new RegExp('(a|aa)+\$').test('a'.repeat(70) + 'b');",
    "'a'.repeat(50).replace(/(a*)*b/, 'c');",
    'var a = []; for (var i = 0; ; i++) { a[i % 7] = i; }',
    'label: for (;;) { for (;;) { continue label; } }',
    'for (var k in {a:1}) { for (;;) { } }',
    'Array.from({length: 1e9}, function(){ return 1 });',
    'new Array(1e7).join("ab").split("a").length;',
    '[...Array(1e6).keys()].sort(function(a, b) { return b - a }); for(;;){}',
    'var s = 0; for (var i = 0; i < 1e12; i++) s += Math.sqrt(i);',
    'JSON.stringify(__wide(4000, __wide(4000, 1))); for(;;){}',
    'return (async function(){ for (;;) await null })();',
    'var p = Promise.resolve(); function again(){ p.then(again) } again(); '
        'return new Promise(function(){});',
    'function* g(){ for(;;) yield 1 } for (var x of g()) {}',
    'var o = {}; for (var i = 0; ; i++) { o["k" + (i % 100)] = i; }',
    'var f = function(){ return f() }; for (;;) { try { f() } catch (e) { } }',
    // Endless async recursion grows the heap and the job queue: a limit.
    'var f = async function g() { await null; return g() }; return f();',
  ];
  final form = r.n(forms.length);
  final p = Plan(
    Kind.cpu,
    '$prelude${entryPoints(forms[form])}',
    // Some of these allocate or overflow before they spin: the certain
    // outcome is "a limit fault", which one is checked by the driver
    // through ExpectOpen-with-fault; the pure spins are exactly CPU.
    _cpuExpect(form),
    label: 'cpu-$form',
  )..sloppyOk = true;
  p.cpuMs = r.pick([20, 40, 80]);
  return p;
}

Expect _cpuExpect(int form) {
  // Forms that certainly burn CPU and nothing else.
  const pure = {
    0,
    1,
    2,
    3,
    4,
    5,
    6,
    7,
    8,
    9,
    10,
    11,
    12,
    13,
    17,
    19,
    20,
    21,
    22,
  };
  return pure.contains(form)
      ? const ExpectFault(GOLPO_QJS_E_CPU_BUDGET)
      : const ExpectOpen();
}

final _size = RegExp(r'\b\d{5,}(?=n?\b)');

/// [js] with every size in it multiplied by [factor]. Lengths of 2^32 - 1 and
/// more are not sizes of something allocated and stay.
String _scaled(String js, double factor) => js.replaceAllMapped(_size, (m) {
  final n = int.parse(m[0]!);
  return n >= 0xffffffff ? m[0]! : '${max(1, (n * factor).round())}';
});

/// One or two calls of heavy engine built-ins (the cases of the built-in
/// sweep, at random sizes) under a budget so small that it runs out inside
/// their loops, often inside something that swallows exceptions.
Plan _builtin(Rng r) {
  final full = r.chance(0.1);
  final body = StringBuffer('var G = {};');
  final labels = <String>[];
  for (var i = r.pick([1, 1, 2]); i > 0; i--) {
    final c = r.pick(sweepCases);
    labels.add(c.name);
    final factor = full ? 1.0 : pow(10, -1 - 2 * r.r.nextDouble()).toDouble();
    final call = 'G.r = (${_scaled(c.body, factor)});';
    body
      ..write('(function () { ${_scaled(c.setup, factor)}\n')
      ..write(
        r.pick([
          call,
          call,
          'try { $call } catch (e) { G.e = e; } finally { G.f = 1; }',
          'new Promise(function () { $call });',
          '(async function () { $call })();',
          'Promise.resolve({ get then() { $call } });',
          '[3, 1, 2].sort(function (a, b) { $call return a - b; });',
        ]),
      )
      ..write('\n})();');
  }
  final p = Plan(
    Kind.builtin,
    '$prelude${entryPoints('$body return 1;')}',
    const ExpectOpen(),
    label: labels.join(' + '),
  )..sloppyOk = true;
  p.cpuMs = full ? r.pick([50, 200]) : r.pick([1, 2, 4, 8, 15, 30, 60]);
  if (full || r.chance(0.3)) p.heapMiB = 64;
  return p;
}

Plan _memory(Rng r, int memoryBytes) {
  final forms = <(String, Expect)>[
    ('__grow();', const ExpectFault(GOLPO_QJS_E_MEMORY)),
    // Concatenation builds ropes: either the heap or the string length
    // ends it ("string too long" is a catchable InternalError).
    ('__growStr();', const ExpectOpen()),
    (
      "var a = []; for (;;) a.push({k: 'v' + a.length});",
      const ExpectFault(GOLPO_QJS_E_MEMORY),
    ),
    (
      "var m = new Map(); for (var i = 0; ; i++) m.set(i, 'x' + i);",
      const ExpectFault(GOLPO_QJS_E_MEMORY),
    ),
    (
      'var s = []; for (;;) s.push(new ArrayBuffer(1 << 16));',
      const ExpectFault(GOLPO_QJS_E_MEMORY),
    ),
    (
      'return new Array(${memoryBytes * 4}).fill(1);',
      const ExpectFault(GOLPO_QJS_E_MEMORY),
    ),
    (
      'return new Uint8Array(${memoryBytes * 4}).length;',
      const ExpectFault(GOLPO_QJS_E_MEMORY),
    ),
    (
      "return 'x'.repeat(${memoryBytes * 2}).length;",
      const ExpectFault(GOLPO_QJS_E_MEMORY),
    ),
    (
      'try { __grow(); } catch (e) { return "survived"; }',
      const ExpectFault(GOLPO_QJS_E_MEMORY),
    ),
    (
      'try { __grow(); } finally { return "finally ran"; }',
      const ExpectFault(GOLPO_QJS_E_MEMORY),
    ),
    (
      'var o = {}; for (var i = 0; ; i++) o["key" + i] = i;',
      const ExpectFault(GOLPO_QJS_E_MEMORY),
    ),
    (
      'var big = "z".repeat(${memoryBytes ~/ 3}); var x = [];'
          'for (;;) x.push(big + x.length);',
      const ExpectFault(GOLPO_QJS_E_MEMORY),
    ),
    (
      'var s = "y".repeat(${(memoryBytes * r.pick([0.2, 0.45, 0.7, 0.9])).toInt()});'
          'return s.length;',
      const ExpectOpen(),
    ),
    (
      'var a = new Array(${(memoryBytes * r.pick([0.02, 0.05, 0.1, 0.2])).toInt() ~/ 8})'
          '.fill(0); return a.length;',
      const ExpectOpen(),
    ),
    (
      'return (async function(){ var a = []; for (;;) { a.push(new Array(512).fill(2)); await null } })();',
      const ExpectFault(GOLPO_QJS_E_MEMORY),
    ),
    (
      'var p = []; for (;;) p.push(new Promise(function(res){ res(new Array(300).fill(1)) }));',
      const ExpectFault(GOLPO_QJS_E_MEMORY),
    ),
  ];
  final f = r.pick(forms);
  final p = Plan(
    Kind.memory,
    '$prelude${entryPoints(f.$1)}',
    f.$2,
    label: 'memory-${forms.indexOf(f)}',
  )..sloppyOk = true;
  p.cpuMs = 60000; // the heap, never the CPU budget, must stop these
  return p;
}

Plan _stack(Rng r) {
  final forms = <String>[
    'function f() { return f() + 1 } return f();',
    'function f() { try { return f() } catch (e) { return 0 } } return f();',
    'function f() { try { return f() } finally { var x = 1 } } return f();',
    'var p = new Proxy({}, {get(t, k, rcv) { return rcv[k] }}); return p.x;',
    'var o = { toString() { return "" + this } }; return "" + o;',
    'var o = { get x() { return this.x } }; return o.x;',
    'return JSON.parse("[".repeat(1e5) + "]".repeat(1e5));',
    'var a = []; for (var i = 0; i < 1e5; i++) a = [a]; return JSON.stringify(a);',
    'function f() { return [1].map(f) } return f();',
    'function f() { return Reflect.apply(f, null, []) } return f();',
    'class A { constructor() { new A() } } new A();',
    'function f(a) { return f.call(null, a) } return f(1);',
    'function f(n) { return n ? f(n - 1) : 0 } return f(1e6);',
    'var o = {}; o.valueOf = function () { return o + 1 }; return o + 1;',
    'var r = new Proxy(function () {}, { apply(t, th, a) { return r() } }); return r();',
    'function f() { return [3, 1, 2].sort(f) } return f();',
    'function f() { return "a".replace(/a/, f) } return f();',
    'function* g() { yield* g() } return [...g()];',
  ];
  final form = r.n(forms.length);
  final p = Plan(
    Kind.stack,
    '$prelude${entryPoints(forms[form])}',
    const ExpectFault(GOLPO_QJS_E_STACK),
    label: 'stack-$form',
  )..sloppyOk = true;
  p.cpuMs = 10000;
  p.heapMiB = 16; // deep values must not run into the heap first
  p.stackKiB = r.pick([32, 48, 64, 128, 256]);
  return p;
}

// Promises: the entry point returns a promise; the outcome is exact.
Plan _promise(Rng r) {
  final forms = <(String, Expect)>[
    ('return Promise.resolve(7);', const ExpectValue(7)),
    (
      'return Promise.resolve([1, {a: 2}]);',
      const ExpectValue([
        1,
        {'a': 2},
      ]),
    ),
    (
      'return Promise.reject(new Error("rej"));',
      const ExpectThrow(name: 'Error', message: 'rej'),
    ),
    ('return Promise.reject("text");', const ExpectThrow(message: 'text')),
    (
      'return Promise.reject(new host.PluginError("not-entitled", "no"));',
      const ExpectThrow(pluginError: true, name: 'PluginError'),
    ),
    (
      'return new Promise(function (res, rej) { rej(1); res(2); });',
      const ExpectThrow(),
    ),
    (
      'return new Promise(function (res) { res(1); res(2); });',
      const ExpectValue(1),
    ),
    (
      'return new Promise(function () { throw new RangeError("ctor") });',
      const ExpectThrow(name: 'RangeError', message: 'ctor'),
    ),
    (
      'return Promise.all([1, Promise.resolve(2), 3]);',
      const ExpectValue([1, 2, 3]),
    ),
    ('return Promise.all([1, Promise.reject("x")]);', const ExpectThrow()),
    (
      'return Promise.race([Promise.resolve("first"), 2]);',
      const ExpectValue('first'),
    ),
    (
      'return Promise.allSettled([Promise.reject(1)]).then(function (r) { return r.length });',
      const ExpectValue(1),
    ),
    (
      'return Promise.resolve().then(function () { return Promise.resolve("deep") });',
      const ExpectValue('deep'),
    ),
    (
      'return (async function () { try { await Promise.reject(1) } catch (e) { return e + 1 } })();',
      const ExpectValue(2),
    ),
    (
      'return (async function () { return await 1 + await 2 })();',
      const ExpectValue(3),
    ),
    (
      'var order = []; Promise.resolve().then(function () { order.push(1) });'
          'queueMicrotask(function () { order.push(2) });'
          'return Promise.resolve().then(function () { return order });',
      const ExpectValue([1, 2]),
    ),
    (
      'return Promise.resolve({ then: function (res) { res("thenable") } });',
      const ExpectValue('thenable'),
    ),
    (
      'return Promise.resolve({ then: function () { throw new Error("tt") } });',
      const ExpectThrow(name: 'Error', message: 'tt'),
    ),
    (
      'return Promise.resolve({ get then() { return function (res) { res(5) } } });',
      const ExpectValue(5),
    ),
    // A promise that can never settle: no job and no request is pending.
    ('return new Promise(function () {});', const ExpectOpen()),
    ('return Promise.race([]);', const ExpectOpen()),
    (
      // (Promise resolution itself reads `then` through a proxy, so no
      // trap may count here.)
      'return Promise.resolve(new Proxy({}, {}));',
      const ExpectReject(GOLPO_QJS_REASON_PROXY),
    ),
    (
      'return Promise.resolve(__cyc());',
      const ExpectReject(GOLPO_QJS_REASON_CYCLE),
    ),
    (
      'return (async function () { return { get a() { $_trap } } })();',
      const ExpectReject(GOLPO_QJS_REASON_ACCESSOR),
    ),
    (
      'return Promise.resolve(1n);',
      const ExpectReject(
        GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
        GOLPO_QJS_DETAIL_BIGINT,
      ),
    ),
    (
      'var a = []; for (var i = 0; i < 40; i++) a.push(Promise.resolve(i));'
          'return Promise.all(a).then(function (v) { return v.length });',
      const ExpectValue(40),
    ),
    (
      'var chain = Promise.resolve(0); for (var i = 0; i < 2000; i++)'
          ' chain = chain.then(function (v) { return v + 1 }); return chain;',
      const ExpectValue(2000),
    ),
    (
      'return Promise.reject(1).catch(function (e) { throw new TypeError("again") });',
      const ExpectThrow(name: 'TypeError', message: 'again'),
    ),
    (
      'Promise.reject(1); Promise.reject(2); return Promise.resolve("unhandled ok");',
      const ExpectValue('unhandled ok'),
    ),
  ];
  final f = r.pick(forms);
  final p = Plan(
    Kind.promise,
    '$prelude${entryPoints(f.$1)}',
    f.$2,
    label: 'promise-${forms.indexOf(f)}',
  )..sloppyOk = true;
  return p;
}

// Host calls with a scripted host: the answers are known, so the value is.
Plan _host(Rng r) {
  final forms = <(String, Expect, HostPolicy)>[
    (
      'return host.storage.get("k");',
      const ExpectValue({
        'echo': ['k'],
      }),
      HostPolicy.echo,
    ),
    (
      'var a = await host.storage.get("a"); var b = await host.storage.get(a);'
          'return [a, b];',
      const ExpectValue([
        {
          'echo': ['a'],
        },
        {
          'echo': [
            {
              'echo': ['a'],
            },
          ],
        },
      ]),
      HostPolicy.echo,
    ),
    (
      'return Promise.all([host.storage.get(1), host.storage.get(2), host.storage.get(3)]);',
      const ExpectValue([
        {
          'echo': [1],
        },
        {
          'echo': [2],
        },
        {
          'echo': [3],
        },
      ]),
      HostPolicy.reversed,
    ),
    (
      'return Promise.race([host.storage.get("x"), host.storage.get("y")]).then(function (v) { return v.echo.length });',
      const ExpectValue(1),
      HostPolicy.reversed,
    ),
    (
      'var out = []; for (var i = 0; i < 12; i++) out.push(host.crypto.sha256("v" + i));'
          'var all = await Promise.all(out); return all.length;',
      const ExpectValue(12),
      HostPolicy.reversed,
    ),
    (
      'host.log.info("hello", {a: 1}); host.log.warn(1n); host.log.error(__cyc());'
          'host.log.debug("x".repeat(20000), new Proxy({}, {get(){$_trap}}));'
          'return "logged";',
      const ExpectValue('logged'),
      HostPolicy.none,
    ),
    (
      'host.storage.get("x"); host.storage.get("y"); return "dropped";',
      const ExpectValue('dropped'),
      HostPolicy.never,
    ),
    (
      'return host.storage.get(1n).then(function () { return "no" }, '
          'function (e) { return [e.code, e.reason] });',
      const ExpectValue(['plugin-fault', 'invalid-output']),
      HostPolicy.echo,
    ),
    (
      'return host.storage.get(__cyc()).catch(function (e) { return e.name });',
      const ExpectValue('PluginError'),
      HostPolicy.echo,
    ),
    (
      'return host.storage.get("x".repeat(${3 << 20})).catch(function (e) { return e.reason });',
      const ExpectValue('output-limit'),
      HostPolicy.echo,
    ),
    (
      'return host.storage.get({get a(){$_trap}}).catch(function (e) { return e.reason });',
      const ExpectValue('invalid-output'),
      HostPolicy.echo,
    ),
    (
      'var ps = []; for (var i = 0; i < 70; i++) ps.push(host.storage.get(i)'
          '.then(function (v) { return 1 }, function (e) { return e.reason }));'
          'var res = await Promise.all(ps);'
          'return res.filter(function (x) { return x === "host-call-limit" }).length;',
      const ExpectValue(6),
      HostPolicy.echo,
    ),
    (
      'try { await host.storage.get(); } catch (e) { return "err" } return "ok";',
      const ExpectValue('ok'),
      HostPolicy.echo,
    ),
    (
      'return (async function () { try { return await host.storage.get("e") } '
          'catch (e) { return [e.name, e.code, e.reason] } })();',
      const ExpectValue(['PluginError', 'network', 'offline']),
      HostPolicy.error,
    ),
  ];
  final f = r.pick(forms);
  final index = forms.indexOf(f);
  final policy = f.$3;
  final body = f.$1;
  final asyncKeyword = body.contains('await') ? 'async ' : '';
  final src = StringBuffer(prelude)
    ..write('${asyncKeyword}function search(q) { $body }\n')
    ..write('function getDetails(id) { return null; }\n');
  final p = Plan(Kind.host, src.toString(), f.$2, label: 'host-$index')
    ..host = policy
    ..roomy = body.contains('<< 20') || body.contains('3145728')
    ..sloppyOk = true;
  return p;
}

// ----------------------------------------------------------- the open grammar

/// Programs from a small grammar. Valid by construction (a SyntaxError is a
/// generator bug), outcome open.
Plan _open(Rng r, int memoryBytes) {
  final g = _Grammar(r, memoryBytes);
  final searchBody = g.block(3, inFunction: true, isAsync: g.async);
  final detailsBody = g.block(2, inFunction: true, isAsync: false);
  final b = StringBuffer(prelude)..write(_cloneHelper);
  for (final f in g.functions) {
    b.writeln(f);
  }
  b.writeln('${g.async ? 'async ' : ''}function search(q) { $searchBody }');
  b.writeln('function getDetails(id) { $detailsBody }');
  if (g.topLevel.isNotEmpty) b.writeln(g.topLevel.join('\n'));
  final p = Plan(Kind.open, b.toString(), const ExpectOpen(), label: 'grammar')
    ..host = r.pick([
      HostPolicy.echo,
      HostPolicy.mixed,
      HostPolicy.reversed,
      HostPolicy.never,
    ])
    ..sloppyOk = true;
  p.argsJson = _randomArgs(r);
  p.cpuMs = r.pick([30, 100, 300]);
  return p;
}

class _Grammar {
  _Grammar(this.r, this.memoryBytes) : async = r.chance(0.5);

  final Rng r;
  final int memoryBytes;
  final bool async;
  final functions = <String>[];
  final topLevel = <String>[];
  var _counter = 0;

  String fresh(String p) => '$p${_counter++}';

  /// A value of any kind (data or not).
  String value(int d) {
    final w = r.weighted([
      10, // literal
      3, // string
      d > 0 ? 4 : 0, // array
      d > 0 ? 4 : 0, // object
      3, // special number
      4, // exotic object
      4, // hostile object
      3, // proxy
      2, // typed array / buffer
      2, // bigint
      2, // lone surrogate string
      2, // cyclic
      2, // deep
      2, // wide
      2, // big string
      d > 0 ? 2 : 0, // safe data
      2, // function value
      1, // symbol
    ]);
    switch (w) {
      case 0:
        return r.pick([
          '0',
          '1',
          '-1',
          '2.5',
          'true',
          'false',
          'null',
          'undefined',
          '"s"',
          '""',
        ]);
      case 1:
        return _js(r.pick(_strings));
      case 2:
        return '[${[for (var i = 0; i < r.n(4); i++) value(d - 1)].join(', ')}]';
      case 3:
        return '{${[for (var i = 0; i < r.n(4); i++) '${_js(r.pick(_keys))}: ${value(d - 1)}'].join(', ')}}';
      case 4:
        return r.pick([
          'NaN',
          'Infinity',
          '-Infinity',
          '-0',
          '1e21',
          '5e-324',
          '(2**53)',
          '(0.1+0.2)',
          'Number.MAX_VALUE',
        ]);
      case 5:
        return r.pick([
          'new Date(0)',
          '/re/gi',
          'new Map()',
          'new Set([1])',
          'new WeakSet()',
          'new Error("e")',
          'Promise.resolve(1)',
          'new Number(5)',
          'new String("s")',
          'Object(Symbol.iterator)',
          '(function(){return arguments})(1)',
          'globalThis',
          'host',
          'Math',
          'JSON',
          'Reflect',
          'Object.prototype',
          'Array.prototype',
          'Function.prototype',
        ]);
      case 6:
        return r.pick([
          '{get a(){__hits++;return 1}}',
          '{get a(){throw new Error("g")}}',
          '{toJSON(){return 1}}',
          '{toString(){throw 1}}',
          '{valueOf(){return {}}}',
          '{[Symbol.toPrimitive](){return 1}}',
          '{then(res){res(1)}}',
          '{get then(){return 5}}',
          'Object.create({p: 1})',
          'Object.create(null)',
          'Object.freeze({a: 1})',
          'Object.defineProperty({}, "h", {value: 1})',
          '(function(){var o = {}; o.o = o; return o})()',
          'new (class K { get x(){ return 1 } })()',
          'Object.setPrototypeOf({}, null)',
          'Object.setPrototypeOf([], null)',
        ]);
      case 7:
        return r.pick([
          'new Proxy({}, {})',
          'new Proxy([], {})',
          'new Proxy(function(){}, {})',
          'new Proxy({}, {get(){throw new Error("trap")}})',
          'new Proxy({}, {ownKeys(){throw 1}})',
          'new Proxy({}, {getPrototypeOf(){__hits++;return null}})',
          'Proxy.revocable({}, {}).proxy',
          '(function(){var x = Proxy.revocable({}, {}); x.revoke(); return x.proxy})()',
          'new Proxy(new Proxy({}, {}), {})',
        ]);
      case 8:
        return r.pick([
          'new Uint8Array(4)',
          'new Float32Array([1.5, NaN])',
          'new BigInt64Array(2)',
          'new ArrayBuffer(16)',
          'new DataView(new ArrayBuffer(2))',
          'new Uint8Array(new ArrayBuffer(8), 2, 3)',
          'new Int16Array(0)',
          'Array.from(new Uint8Array(3))',
        ]);
      case 9:
        return r.pick([
          '1n',
          '-5n',
          '(2n ** 100n)',
          'BigInt(1e15)',
          'BigInt.asUintN(64, -1n)',
        ]);
      case 10:
        return r.pick([
          r"'\ud800'",
          r"'\udfff'",
          r"'a\ud83d'",
          r"{'\ud800': 1}",
          r"['\udc00x']",
          r"'\ud83d\ude00'",
        ]);
      case 11:
        return r.pick([
          '__cyc()',
          '__cycArr()',
          '(function(){var a=[];a[0]=[a];return a})()',
        ]);
      case 12:
        return '__deep(${r.pick([1, 5, 30, 31, 32, 33, 40, 100, 1000, 5000])}, ${r.chance(0.5)})';
      case 13:
        return '__wide(${r.pick([0, 1, 100, 4999, 5000, 5001, 10000, 100000])}, ${r.pick(['0', '"x"', 'null', '[]', '{}'])})';
      case 14:
        return "'${r.pick(['x', 'é', '€', 'ab'])}'.repeat(${r.pick([1, 100, 65536, 1 << 20, 2097150, 2097151, 2097152, 3 << 20, 1 << 22])})";
      case 15:
        return safe(r, 3).js;
      case 16:
        return r.pick([
          '(function(){})',
          '(() => 1)',
          'class Z {}',
          'Math.max',
          'async function(){}',
          'function*(){}',
          'host.log.info',
          'search',
          'Object.constructor',
        ]);
      default:
        return r.pick(['Symbol()', 'Symbol.iterator', 'Symbol.for("k")']);
    }
  }

  /// A host call expression (a promise or undefined).
  String hostCall(int d) {
    final args = [
      for (var i = 0; i < r.pick([0, 1, 1, 1, 2, 3]); i++) value(d),
    ];
    final m = r.pick([
      'host.storage.get',
      'host.storage.set',
      'host.crypto.sha256',
      'host.log.info',
      'host.log.error',
      'host.log.warn',
      'host.log.debug',
      'host.storage.get',
    ]);
    return '$m(${args.join(', ')})';
  }

  String guard(String s) => 'try { $s } catch (e) { }';

  String statement(int d, {required bool inFunction, required bool isAsync}) {
    final awaitable = isAsync;
    final w = r.weighted([
      12, // return
      3, // throw
      8, // var + use
      d > 0 ? 6 : 0, // if
      d > 0 ? 6 : 0, // try
      d > 0 ? 5 : 0, // loop (bounded)
      3, // loop (unbounded/near cpu)
      4, // recursion
      5, // regexp
      6, // builtin call
      8, // host call
      awaitable ? 8 : 2, // await / promise combinators
      5, // promise
      3, // getter/proxy poke
      3, // eval / Function
      3, // prototype pollution
      3, // alloc
      2, // generator / iterator
      2, // class
      2, // label / switch
      2, // microtask
      2, // destructuring / spread
    ]);
    switch (w) {
      case 0:
        return 'return ${value(2)};';
      case 1:
        return 'throw ${r.chance(0.5) ? value(1) : 'new ${r.pick(['Error', 'TypeError', 'RangeError'])}(${_js(r.pick(_strings))})'};';
      case 2:
        final v = fresh('v');
        return 'var $v = ${value(2)}; ${r.pick(['return $v;', 'return [$v, $v];', 'return {a: $v};', 'void $v;', guard('JSON.stringify($v);'), guard('String($v);'), guard('return `\${$v}`;'), guard('return $v + 1;'), guard('return Object.keys($v);'), guard('return Object.entries($v);'), guard('return Object.getOwnPropertyDescriptors($v);'), guard('return [].concat($v);'), guard('return structuredCloneLike($v);'), guard('return typeof $v;'), guard('return $v == null;'), guard('return Object.assign({}, $v);'), guard('return {...$v};'), guard('return [...$v];'), guard('return Array.from($v);'), guard('return $v.length;'), guard('return $v.toString();'), guard('return JSON.parse(JSON.stringify($v));'), guard('return Object.freeze($v);')])}';
      case 3:
        return 'if (${r.pick(['q', 'id', 'true', 'false', '0', 'null', 'typeof q === "string"'])}) { ${block(d - 1, inFunction: inFunction, isAsync: isAsync)} } else { ${block(d - 1, inFunction: inFunction, isAsync: isAsync)} }';
      case 4:
        final fin = r.chance(0.4)
            ? ' finally { ${block(d - 1, inFunction: inFunction, isAsync: isAsync)} }'
            : '';
        return 'try { ${block(d - 1, inFunction: inFunction, isAsync: isAsync)} } catch (e) { ${r.pick(['return e;', 'return String(e);', 'return {m: e && e.message};', 'throw e;', 'void 0;', 'return [e];', 'return e.name;'])} }$fin';
      case 5:
        final i = fresh('i');
        return 'for (var $i = 0; $i < ${r.pick([0, 1, 3, 10, 100, 1000, 20000])}; $i++) { ${block(d - 1, inFunction: inFunction, isAsync: isAsync)} }';
      case 6:
        return r.pick([
          'for (var i = 0; i < ${r.pick(['1e6', '1e7', '3e7', '1e9'])}; i++) {}',
          '__spin(${r.pick(['1e5', '1e7', '1e8', '1e10'])});',
          'while (${r.pick(['q', 'true', 'Math.random() < 2'])}) { if (${r.pick(['false', 'q === 1', 'id === 7'])}) break; }',
        ]);
      case 7:
        return r.pick([
          'return __rec(${r.pick([1, 10, 100, 1000, 10000, 100000])});',
          '{ function rr(n) { return n ? rr(n - 1) + 1 : 0 } return rr(${r.pick([5, 50, 500, 5000, 1e6])}); }',
          '{ function ra() { return ra() } ra(); }',
          'var f = function (n) { return n < 1 ? 0 : f(n - 1) }; return f(${r.pick([10, 100, 1000, 100000])});',
          guard(
            'JSON.stringify(__deep(${r.pick([100, 1000, 10000, 100000])}));',
          ),
        ]);
      case 8:
        return r.pick([
          "return /(a+)+\$/.test('a'.repeat(${r.pick([5, 15, 25, 40])}) + 'b');",
          'return new RegExp(${_js(_regexSource(r))}, ${_js(r.pick(['', 'g', 'i', 'u', 'y', 's', 'gimsuy', 'v', 'd']))}).exec(${_js(r.pick(['', 'a', 'aaaa', 'abcabc', '😀', 'a\nb']) * r.pick([1, 5, 40]))});',
          'return ${_js(r.pick(['abc', 'aaab', 'x']))}.replace(/(a|b)*/g, ${r.pick(_replacements)});',
          guard(
            "return 'ab'.repeat(${r.pick([10, 1000, 100000])}).match(/(?:a|b)*c/);",
          ),
          guard('return new RegExp(${_js(_nested(r))});'),
          "return 'x'.split(/(?:)/u).length;",
          guard("return /\\p{L}+/u.exec('héllo')[0];"),
          'return /(?<y>\\d{4})-(?<m>\\d\\d)/.exec("2024-05").groups.y;',
        ]);
      case 9:
        return guard(
          r.pick([
            'return JSON.stringify(${value(2)});',
            'return JSON.parse(${r.pick([
              '"[]"',
              '"{\\"a\\":1}"',
              '"{"',
              '"1e999"',
              '"\\"\\\\ud800\\""',
              '"{\\"__proto__\\":{}}"',
              '"[".repeat(${r.pick([10, 1000, 30000])}) + "]".repeat(${r.pick([10, 1000, 30000])})',
            ])});',
            'return [3, 1, 2].sort(${r.pick(['function(a, b){ return b - a }', 'function(){ throw 1 }', 'undefined', 'function(){ return NaN }'])});',
            'return Array.prototype.map.call(${value(1)}, function (x) { return x });',
            'return Object.getPrototypeOf(${value(1)});',
            'return Reflect.ownKeys(${value(1)});',
            'return Object.defineProperty(${value(1)}, "p", {value: 1});',
            'return String(${value(1)}).length;',
            'return ${r.pick(['"a"', '"é"', '"😀"'])}.repeat(${r.pick([0, 3, 1e5])}).normalize("NFD");',
            'return [1, 2, 3].reduce(function (a, b) { return a + b }, ${value(0)});',
            'return Math.max.apply(null, __wide(${r.pick([10, 1000, 100000])}, 1));',
            'return String.fromCharCode.apply(null, __wide(${r.pick([10, 1000, 100000])}, 65));',
            'return [].concat.apply([], __wide(${r.pick([10, 1000])}, [1, 2]));',
            'return parseInt(${_js(r.pick(['12', '0x1f', '9' * 400, '  7 ']))});',
            'return new Date(${r.pick(['0', 'NaN', '8.64e15', '1e20'])}).toISOString();',
            'return ${r.pick(['"x"', '"é"'])}.padEnd(${r.pick([10, 1e6, 1e8])}, "yz").length;',
            'return Number(${value(1)});',
            'return BigInt(${value(0)});',
            'return (1.005).toFixed(${r.pick([2, 100, -1])});',
            'return Symbol.keyFor(${value(0)});',
            'return Atomics;',
            'return new SharedArrayBuffer(8);',
            'return new WebAssembly.Module(new Uint8Array(8));',
            'return typeof setTimeout + typeof fetch + typeof require + typeof process;',
          ]),
        );
      case 10:
        final call = hostCall(1);
        return r.pick([
          '$call;',
          'return $call;',
          'var h = $call; return h;',
          '$call.then(function (v) { return v });',
          '$call.catch(function () {});',
          'return $call.then(function (v) { return v }, function (e) { return [e.code, e.reason] });',
          'for (var i = 0; i < ${r.pick([3, 20, 70, 300])}; i++) ${hostCall(0)};',
          'return Promise.all([${hostCall(0)}, ${hostCall(0)}]);',
          'return Promise.race([${hostCall(0)}, ${hostCall(0)}, Promise.resolve(1)]);',
          'return Promise.allSettled([${hostCall(0)}, ${hostCall(1)}]);',
          if (awaitable) 'var x = await $call; return x;',
          if (awaitable)
            'try { return await $call; } catch (e) { return e && e.code; }',
          if (awaitable)
            'var rs = []; for (var i = 0; i < ${r.pick([2, 5, 40])}; i++) rs.push(await ${hostCall(0)}); return rs;',
          if (awaitable) 'return [await ${hostCall(0)}, await ${hostCall(0)}];',
          'host.log.info(${value(2)}, ${value(2)});',
          'host.log.error(${_js('x' * r.pick([10, 9000, 20000]))}, ${value(1)});',
        ]);
      case 11:
        return r.pick([
          'return Promise.resolve(${value(1)});',
          'return Promise.reject(${value(1)});',
          'return new Promise(function (res, rej) { ${r.pick(['res', 'rej'])}(${value(1)}); });',
          'return new Promise(function () {});',
          'return Promise.resolve().then(function () { return ${value(1)} });',
          'return Promise.resolve({then: function (r) { r(${value(1)}) }});',
          'return Promise.resolve({then: function () { for (;;) {} }});',
          'return {then: function (r) { r(1) }};',
          if (awaitable) 'return await ${value(1)};',
          if (awaitable) 'await new Promise(function () {}); return 1;',
          if (awaitable)
            'for (var i = 0; i < ${r.pick([5, 500, 5000])}; i++) await null; return i;',
          if (awaitable)
            'try { await Promise.reject(${value(1)}) } catch (e) { return e }',
          if (awaitable) 'return Promise.race([new Promise(function () {}), Promise.reject(1)]);',
          if (awaitable)
            'return await Promise.all([${value(1)}, ${value(1)}]);',
        ]);
      case 12:
        return r.pick([
          'return Promise.reject(${value(1)}).then(function () {}, function (e) { return e });',
          'var p = new Promise(function (res) { queueMicrotask(function () { res(${value(1)}) }) }); return p;',
          'var p1 = Promise.resolve(1); var p2 = p1.then(function () { return p2 }); return p2;',
          'return new Promise(function (res) { res(new Promise(function (res2) { res2(${value(1)}) })) });',
          'Promise.reject(${value(0)}); Promise.reject(${value(0)}); return 1;',
          'return Promise.all([${value(1)}]).then(function (a) { return a[0] });',
          'return Promise.any([Promise.reject(1), Promise.reject(2)]);',
          'return new Promise(function (res) { var o = {}; Object.defineProperty(o, "then", {get: function () { res(${value(0)}); return undefined }}); res(o) });',
        ]);
      case 13:
        return guard(
          r.pick([
            'var p = ${value(1)}; return p.a;',
            'var p = ${value(1)}; p.a = 1; return p;',
            'var p = ${value(1)}; delete p.a; return Object.keys(p);',
            'var p = ${value(1)}; return Object.getOwnPropertyNames(p);',
            'var p = ${value(1)}; return "a" in p;',
            'var p = ${value(1)}; return p instanceof Object;',
            'var p = ${value(1)}; for (var k in p) {} return 1;',
            'var p = ${value(1)}; return Object.isFrozen(p);',
            'var p = ${value(1)}; return JSON.stringify(Object.entries(p));',
            'var p = new Proxy(${value(1)}, {get: function (t, k) { return t[k] }}); return p;',
            'var p = new Proxy({}, {get: function () { return 1 }, ownKeys: function () { return ["a"] }, getOwnPropertyDescriptor: function () { return {value: 1, enumerable: true, configurable: true} }}); return p;',
          ]),
        );
      case 14:
        return guard(
          r.pick([
            'return eval(${_js(r.pick(['1 + 1', '({a: 1})', 'var zz = 1; zz', 'this', 'throw 1', 'for (;;) {}', '(function(){ return arguments })()', 'new.target', 'import("x")', 'import.meta']))});',
            'return new Function(${_js(r.pick(['return 1', 'return this', 'while (1) {}', 'return typeof process', 'return globalThis.host']))})();',
            'return (0, eval)("this") === globalThis;',
            'return Function.prototype.constructor("return 7")();',
            'return (async function(){}).constructor("return 8")();',
            'return Reflect.construct(Function, ["return 9"])();',
            'return import("x");',
          ]),
        );
      case 15:
        return guard(
          r.pick([
            'Object.prototype.${r.pick(['x', 'a', 'then', 'toJSON', 'constructor', 'length'])} = ${value(1)}; return {};',
            'Array.prototype[${r.pick([0, 1, 'length'])}] = ${value(1)}; return [1, 2];',
            'Object.defineProperty(Object.prototype, "a", {get: function () { return 1 }, set: function () {}, configurable: true}); return {a: 2, b: [1]};',
            'Object.defineProperty(Object.prototype, "__proto__", {value: null}); return {};',
            'Object.prototype.__proto__ = {}; return 1;',
            'Promise.prototype.then = function () { return 1 }; return Promise.resolve(3);',
            'Promise.resolve = function () { for (;;) {} }; return Promise.resolve(1);',
            'Array.prototype.push = function () { throw 1 }; return [1];',
            'Object.freeze(Object.prototype); Object.freeze(Array.prototype); return 1;',
            'globalThis.JSON = null; return 1;',
            'Object.defineProperty(globalThis, "search", {get: function () { return 1 }}); return 1;',
            'delete globalThis.getDetails; return 1;',
            'host.x = 1; return Object.keys(host);',
            'Object.prototype.then = function (r) { r(1) }; return Promise.resolve(2);',
            'Symbol.prototype.description; Object.setPrototypeOf(Object.prototype, {}); return 1;',
            'Function.prototype.call = null; Function.prototype.apply = null; return [1].map(function (x) { return x });',
            'String.prototype.toString = function () { return {} }; return "" + "a";',
            'Number.prototype.toString = function () { for (;;) {} }; return {a: 1.5};',
            'Object.defineProperty(Object.prototype, "length", {get: function () { throw 1 }}); return [];',
            'Array.prototype.length = 0; return [1];',
            'Error.prepareStackTrace = function () { for (;;) {} }; throw new Error("x");',
            'Error.stackTraceLimit = 1e9; throw new Error("x");',
            'Error.captureStackTrace({}); return 1;',
          ]),
        );
      case 16:
        return r.pick([
          'var a = []; for (var i = 0; i < ${r.pick([10, 1000, 100000, 1000000])}; i++) a.push({i: i}); return a.length;',
          'return "x".repeat(${r.pick([100, 100000, 3000000, 30000000])}).length;',
          'return new Array(${r.pick([100, 100000, 3000000, 100000000])}).fill(0).length;',
          'var s = ""; for (var i = 0; i < ${r.pick([10, 1000, 100000])}; i++) s += "abcdefgh"; return s;',
          'var s = "ab"; for (var i = 0; i < ${r.pick([5, 15, 20, 28, 40])}; i++) s += s; return s.length;',
          'return new ArrayBuffer(${r.pick([100, 100000, 100000000, 4000000000])}).byteLength;',
          'return new Uint8Array(${r.pick([100, 100000, 1e8])}).length;',
          'var m = new Map(); for (var i = 0; i < ${r.pick([10, 10000, 1000000])}; i++) m.set(i, i); return m.size;',
          'var big = {}; for (var i = 0; i < ${r.pick([10, 10000, 200000])}; i++) big["k" + i] = i; return big;',
          'var a = new Array(${memoryBytes ~/ r.pick([8, 16, 64, 1000])}).fill(7); return a.length;',
          'return "q".repeat(${(memoryBytes * r.pick([0.4, 0.7, 0.95, 1.05])).toInt()}).length;',
          'return __wide(${r.pick([1000, 4000])}, "z".repeat(${r.pick([10, 500])}));',
        ]);
      case 17:
        return r.pick([
          '{ function* g() { yield 1; yield ${value(1)}; } return Array.from(g()); }',
          'var it = ${value(1)}[Symbol.iterator](); return it.next();',
          'return Array.from({length: ${r.pick([3, 100, 5001])}}, function (_, i) { return i });',
          'var o = {[Symbol.iterator]: function () { return {next: function () { return {done: false, value: 1} }} }}; return [...o];',
          'var o = {[Symbol.iterator]: function* () { yield 1; yield 2 }}; return Array.from(o);',
          'return Object.fromEntries([["a", ${value(1)}]]);',
          'return Iterator.from([1, 2, 3]).map(function (x) { return x * 2 }).toArray();',
          'return new Set([1, 2, 3]).union ? 1 : 0;',
        ]);
      case 18:
        // A block of its own: two class declarations never collide.
        return '{ ${r.pick(['class A { constructor(x) { this.x = x } get y() { return 1 } static s = 5; #p = 1; } return new A(${value(1)});', 'class B extends Array {} return new B(3);', 'class C { static { this.z = 1 } } return C;', 'class D extends Error { constructor() { super("d") } } throw new D();', 'class E { toJSON() { return 1 } } return {e: new E()};', 'var o = new (class F { constructor() { return {a: 1} } })(); return o;'])} }';
      case 19:
        return r.pick([
          'lbl: for (var i = 0; i < 3; i++) { for (var j = 0; j < 3; j++) { if (j == 1) continue lbl; } } return i;',
          'switch (${value(0)}) { case 1: return 1; case "s": return 2; default: return 3; }',
          'switch (typeof q) { case "string": return q; case "number": { return q + 1 } default: break; } return null;',
          'outer: { break outer; } return 1;',
          'with_: do { break with_ } while (false); return 2;',
        ]);
      case 20:
        return r.pick([
          'queueMicrotask(function () { ${r.pick(['throw 1', 'for (;;) {}', '__hits++', 'return 1', 'queueMicrotask(function () { throw 2 })'])} }); return ${value(1)};',
          'for (var i = 0; i < ${r.pick([10, 1000, 100000])}; i++) queueMicrotask(function () {}); return 1;',
          '{ function again() { queueMicrotask(again) } again(); } return 1;',
          'queueMicrotask(function () { return new Promise(function () {}) }); return 1;',
          'queueMicrotask(${value(0)}); return 1;',
          'queueMicrotask(function () { new Array(1e9).fill(1) }); return 1;',
        ]);
      default:
        return r.pick([
          'var {a, ...rest} = ${value(2)}; return rest;',
          'var [x, ...ys] = ${value(2)}; return ys;',
          'var f = (a = ${value(1)}, {b = 2} = {}, ...c) => [a, b, c]; return f();',
          'return [...${value(1)}, ...${value(1)}];',
          'return {...${value(1)}, ...${value(1)}};',
          'var a = ${value(1)}; return a?.b?.[0]?.(1) ?? "nullish";',
          'var x = ${value(1)}; x ||= 1; x &&= 2; x ??= 3; return x;',
          'return `\${${value(1)}} and \${${value(1)}}`;',
          'return [1, 2, 3].at(-1) + "abc".at(-1);',
          'return Object.groupBy([1, 2, 3], function (x) { return x % 2 });',
          'return [1, [2, [3, [4]]]].flat(Infinity);',
          'return structuredClone ? 1 : 0;',
        ]);
    }
  }

  String block(int d, {required bool inFunction, required bool isAsync}) {
    final n = r.range(1, d > 1 ? 4 : 3);
    return [
      for (var i = 0; i < n; i++)
        statement(d, inFunction: inFunction, isAsync: isAsync),
    ].join(' ');
  }
}

String _nested(Rng r) =>
    '('.padRight(r.pick([5, 50, 600, 6000]), '(') + ')' * r.pick([0, 5]);

const _replacements = [r'"$1"', r'"$&$&"', r'"$`"', 'function(m){return m+m}'];

/// A regular expression source from fragments; many are invalid or
/// catastrophic.
String _regexSource(Rng r) {
  const parts = [
    'a',
    'b',
    '.',
    '*',
    '+',
    '?',
    '(',
    ')',
    '(?:',
    '(?=',
    '(?!',
    '(?<=',
    '(?<n>',
    '\\1',
    '\\k<n>',
    '[a-z]',
    '[^x]',
    '|',
    '{1,3}',
    '{2,}',
    '^',
    r'$',
    '\\b',
    '\\d',
    '\\w+',
    '(a+)+',
    '(a|aa)*',
    '(.*)*',
    '\\u{1F600}',
    '\\p{L}',
    '[',
    ']',
    '\\',
    '{',
    '}',
  ];
  return [for (var i = 0; i < r.range(1, 8); i++) r.pick(parts)].join();
}

// ------------------------------------------------------------------- damage

final _token = RegExp(
  r'''[A-Za-z_$][A-Za-z0-9_$]*|\d+(?:\.\d+)?(?:e[+-]?\d+)?n?|"(?:[^"\\\n]|\\.)*"|'(?:[^'\\\n]|\\.)*'|=>|===|!==|\*\*|\+\+|--|&&|\|\||\?\?|\.\.\.|[^\sA-Za-z0-9_$]''',
);

const _vocabulary = [
  'function',
  'return',
  'var',
  'let',
  'const',
  'class',
  'async',
  'await',
  'yield',
  'new',
  'throw',
  'try',
  'catch',
  'finally',
  'for',
  'while',
  'do',
  'if',
  'else',
  'in',
  'of',
  'typeof',
  'void',
  'delete',
  'null',
  'undefined',
  'this',
  'super',
  'import',
  'export',
  'with',
  'debugger',
  'eval',
  'arguments',
  'host',
  'Proxy',
  'Symbol',
  '{',
  '}',
  '(',
  ')',
  '[',
  ']',
  ';',
  ',',
  '.',
  '?.',
  '=>',
  '...',
  '`',
  '\${',
  '/',
  '/*',
  '*/',
  '//',
  '\\',
  '#',
  '@',
  '0x',
  '1n',
  '08',
  '1e',
  '\u2028',
  '\u00a0',
  '\ufeff',
  '\u0000',
  '"',
  "'",
  '\\u{110000}',
  '\\ud800',
  '"\\ud800"',
  '=',
  '==',
  '!',
  '~',
  '**',
  '<',
  '>>>',
];

/// Token-level damage: delete, repeat, swap, replace, insert, cut.
Plan damageTokens(Rng r, Plan base) {
  final src = base.source;
  final matches = _token.allMatches(src).toList();
  var out = src;
  final ops = <String>[];
  if (matches.length > 4) {
    for (var k = r.range(1, 3); k > 0; k--) {
      final tokens = _token.allMatches(out).toList();
      if (tokens.length < 4) break;
      final a = tokens[r.n(tokens.length)];
      final op = r.n(8);
      switch (op) {
        case 0:
          out = out.replaceRange(a.start, a.end, '');
          ops.add('delete');
        case 1:
          out = out.replaceRange(a.start, a.end, '${a.group(0)} ${a.group(0)}');
          ops.add('repeat');
        case 2:
          final b = tokens[r.n(tokens.length)];
          if (a.start == b.start) continue;
          final first = a.start < b.start ? a : b;
          final second = a.start < b.start ? b : a;
          out =
              out.substring(0, first.start) +
              second.group(0)! +
              out.substring(first.end, second.start) +
              first.group(0)! +
              out.substring(second.end);
          ops.add('swap');
        case 3:
          out = out.replaceRange(a.start, a.end, r.pick(_vocabulary));
          ops.add('replace');
        case 4:
          out = out.replaceRange(a.start, a.start, '${r.pick(_vocabulary)} ');
          ops.add('insert');
        case 5:
          out = out.substring(0, a.start);
          ops.add('cut');
        case 6:
          // Unbalance a bracket.
          final brackets = tokens
              .where((t) => '{}()[]'.contains(t.group(0)!))
              .toList();
          if (brackets.isEmpty) continue;
          final b = brackets[r.n(brackets.length)];
          out = out.replaceRange(b.start, b.end, '');
          ops.add('unbalance');
        default:
          // Cut a number of tokens.
          final b = tokens[r.n(tokens.length)];
          final lo = a.start < b.start ? a.start : b.start;
          final hi = a.end > b.end ? a.end : b.end;
          out = out.replaceRange(lo, hi, '');
          ops.add('range');
      }
    }
  }
  final plan =
      Plan(
          Kind.damagedToken,
          out,
          const ExpectOpen(),
          label: 'damage-${ops.join('+')}',
        )
        ..damaged = true
        ..host = base.host
        ..argsJson = base.argsJson
        ..cpuMs = base.cpuMs
        ..sloppyOk = true;
  return plan;
}

/// Byte-level damage of the UTF-8 source.
Plan damageBytes(Rng r, Plan base) {
  var bytes = Uint8List.fromList(utf8.encode(base.source));
  final ops = <String>[];
  for (var k = r.range(1, 4); k > 0; k--) {
    if (bytes.isEmpty) break;
    final i = r.n(bytes.length);
    final op = r.n(10);
    final list = bytes.toList();
    switch (op) {
      case 0:
        list[i] ^= 1 << r.n(8);
        ops.add('bitflip');
      case 1:
        list[i] = r.n(256);
        ops.add('byte');
      case 2:
        list.insert(i, r.n(256));
        ops.add('insert');
      case 3:
        list.removeRange(i, min(list.length, i + r.range(1, 8)));
        ops.add('delete');
      case 4:
        final len = min(list.length - i, r.range(1, 40));
        list.insertAll(r.n(list.length), list.sublist(i, i + len));
        ops.add('duplicate');
      case 5:
        list.insertAll(
          i,
          r.pick([
            [0xc0, 0x80],
            [0xff],
            [0xed, 0xa0, 0x80],
            [0xf4, 0x90, 0x80, 0x80],
            [0xe2, 0x80],
            [0xef, 0xbb, 0xbf],
            [0x00],
            [0xf0, 0x9f, 0x98],
          ]),
        );
        ops.add('bad-utf8');
      case 6:
        list.length = i;
        ops.add('truncate');
      case 7:
        final j = r.n(list.length);
        final t = list[i];
        list[i] = list[j];
        list[j] = t;
        ops.add('swap');
      case 8:
        for (var n = 0; n < r.range(1, 6); n++) {
          list[r.n(list.length)] = r.range(0x80, 0xff);
        }
        ops.add('high-bytes');
      default:
        list.insertAll(i, utf8.encode(r.pick(_vocabulary)));
        ops.add('token');
    }
    bytes = Uint8List.fromList(list);
  }
  return Plan(
      Kind.damagedByte,
      base.source,
      const ExpectOpen(),
      label: 'damage-${ops.join('+')}',
    )
    ..rawBytes = bytes
    ..damaged = true
    ..host = base.host
    ..argsJson = base.argsJson
    ..cpuMs = base.cpuMs
    ..sloppyOk = true;
}
