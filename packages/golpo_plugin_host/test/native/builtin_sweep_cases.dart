/// The cases of `builtin_sweep_test.dart` (task 1.28 of add-plugin-runtime):
/// one call, or one loop of calls, of an engine built-in with hostile input,
/// sized for the shipped heap limit (64 MiB). Each case is a name, the
/// JavaScript that prepares the input (run under a roomy budget) and the
/// expression that is measured.
library;

class SweepCase {
  const SweepCase(this.name, this.setup, this.body);

  final String name;
  final String setup;
  final String body;

  /// The program: `f` runs [body] once and returns nothing. The last statement
  /// keeps the setup's last value away from the value boundary.
  String get source =>
      'var G = {}; $setup\nfunction f() { G.r = ($body); return 1; }\n0;';
}

const int _m = 1 << 20;

// Strings that leave room for a result of the same size.
const _s8 = "var S = 'x'.repeat(${28 * _m});";
const _s16 = "var S = '\\u4e00'.repeat(${14 * _m});";
const _rope =
    "var R = 'xy'; for (var i = 0; i < 28; i++) R = R + R;"
    "var Q = 'xy'; for (var i = 0; i < 28; i++) Q = Q + Q;";
const _sparse = 'var A = []; A.length = 4294967295; A[7] = 1;';
const _like = 'var L = {length: 9007199254740991, 0: 1};';
const _dense =
    'var D = []; for (var i = 0; i < 1500000; i++) D.push(i ^ 21845);';
const _f64 =
    'var T = new Float64Array(${3 * _m});'
    'for (var i = 0; i < T.length; i++) T[i] = (i * 7919) % 1000003;';
const _u8 = 'var U = new Uint8Array(${28 * _m});';
const _proxy = 'var P = new Proxy({length: 9007199254740991}, {});';
const _big = 'var B = (1n << 1000000n) - 1n; var C = (1n << 500000n) - 3n;';
const _strs =
    "var W = []; for (var i = 0; i < 400000; i++) W.push('k' + (i * 7919 % 400000));";
// A million references to one string, compared with an equally long one that
// differs at the end.
const _longStrings =
    "var X1 = 'x'.repeat(${2 * _m}), V = X1 + 'y', D = new Array(1000000).fill(X1 + 'z');"
    'var K = new Map(); for (var i = 0; i < 8; i++) K.set(X1 + i, i);';
const _set =
    'var X = new Set(), Y = new Set();'
    'for (var i = 0; i < 300000; i++) { X.add(i); Y.add(i); }';
const _pairs =
    'var E = []; for (var i = 0; i < 200000; i++) E.push(["k" + i, i]);';

/// Array methods, by receiver.
const Map<String, String> _arrayCalls = {
  'at': 'at(-1)',
  'concat': 'concat([1])',
  'copyWithin': 'copyWithin(1, 0)',
  'copyWithin back': 'copyWithin(0, 1)',
  'every': 'every(Boolean)',
  'fill': 'fill(0)',
  'filter': 'filter(Boolean)',
  'find': 'find(Number.isNaN)',
  'findLast': 'findLast(Number.isNaN)',
  'flat': 'flat(9)',
  'flatMap': 'flatMap(Boolean)',
  'forEach': 'forEach(Boolean)',
  'includes': "includes('q')",
  'indexOf': "indexOf('q')",
  'join': "join('')",
  'join sep': "join('abc')",
  'lastIndexOf': "lastIndexOf('q')",
  'map': 'map(Number)',
  'pop': 'pop()',
  'push': 'push(1)',
  'reduce': 'reduce(Math.max)',
  'reduceRight': 'reduceRight(Math.max)',
  'reverse': 'reverse()',
  'shift': 'shift()',
  'slice': 'slice(1)',
  'some': 'some(Number.isNaN)',
  'sort': 'sort()',
  'sort native cmp': 'sort(Math.max)',
  'splice': 'splice(1, 1)',
  'splice insert': 'splice(1, 0, 1, 2)',
  'toLocaleString': 'toLocaleString()',
  'toReversed': 'toReversed()',
  'toSorted': 'toSorted()',
  'toSpliced': 'toSpliced(1, 1)',
  'toString': 'toString()',
  'unshift': 'unshift(1)',
  'with': 'with(1, 2)',
};

const Map<String, String> _typedCalls = {
  'copyWithin': 'copyWithin(1, 0)',
  'every': 'every(Number.isFinite)',
  'fill': 'fill(1)',
  'filter': 'filter(Boolean)',
  'includes': 'includes(-5)',
  'indexOf': 'indexOf(-5)',
  'join': "join('')",
  'lastIndexOf': 'lastIndexOf(-5)',
  'map': 'map(Number)',
  'reverse': 'reverse()',
  'set': 'set(T0)',
  'slice': 'slice(1)',
  'sort': 'sort()',
  'sort native cmp': 'sort(Math.max)',
  'subarray': 'subarray(1)',
  'toLocaleString': 'toLocaleString()',
  'toReversed': 'toReversed()',
  'toSorted': 'toSorted()',
  'with': 'with(1, 2)',
};

const Map<String, String> _stringCalls = {
  'at': 'at(-1)',
  'big': 'big()',
  'charCodeAt': 'charCodeAt(5)',
  'codePointAt': 'codePointAt(5)',
  'concat': "concat('abc')",
  'endsWith': 'endsWith(S)',
  'includes': "includes('xy')",
  'indexOf': "indexOf('q')",
  'isWellFormed': 'isWellFormed()',
  'lastIndexOf': "lastIndexOf('q')",
  'lastIndexOf long': "lastIndexOf('qx')",
  'localeCompare': "localeCompare(S + '')",
  'match': 'match(/q/)',
  'normalize': 'normalize()',
  'normalize NFKD': "normalize('NFKD')",
  'padEnd': "padEnd(${56 * _m}, 'ab')",
  'padStart': "padStart(${56 * _m}, 'ab')",
  'repeat': 'repeat(2)',
  'replace': "replace('q', 'r')",
  'replace regexp': "replace(/x/g, '')",
  'replaceAll': "replaceAll('x', '')",
  'replaceAll same': "replaceAll('x', 'y')",
  'replaceAll pattern': "replaceAll('x', '\$&')",
  'search': 'search(/q/)',
  'slice': 'slice(1)',
  'split': "split('')",
  'split miss': "split('q')",
  'split limit': "split('x', 1)",
  'startsWith': 'startsWith(S)',
  'substring': 'substring(1)',
  'toLowerCase': 'toLowerCase()',
  'toUpperCase': 'toUpperCase()',
  'toWellFormed': 'toWellFormed()',
  'trim': 'trim()',
  'trimStart': 'trimStart()',
};

final List<SweepCase> sweepCases = [
  for (final MapEntry(:key, :value) in _arrayCalls.entries) ...[
    SweepCase('Array.$key sparse', _sparse, 'A.$value'),
    SweepCase('Array.$key dense', _dense, 'D.$value'),
    SweepCase(
      'Array.$key array-like',
      _like,
      'Array.prototype.${value.replaceFirst('(', '.call(L, ').replaceFirst(', )', ')')}',
    ),
    SweepCase(
      'Array.$key proxy',
      _proxy,
      'Array.prototype.${value.replaceFirst('(', '.call(P, ').replaceFirst(', )', ')')}',
    ),
  ],
  for (final MapEntry(:key, :value) in _typedCalls.entries) ...[
    SweepCase('Float64Array.$key', '$_f64 var T0 = T.slice();', 'T.$value'),
    SweepCase('Uint8Array.$key', '$_u8 var T0 = U.slice();', 'U.$value'),
  ],
  for (final MapEntry(:key, :value) in _stringCalls.entries) ...[
    SweepCase('String.$key', _s8, 'S.$value'),
    SweepCase('String.$key wide', _s16, 'S.$value'),
  ],

  // ---- arrays, other forms
  const SweepCase('Array.from length', '', 'Array.from({length: 4294967295})'),
  const SweepCase(
    'Array.from length 2^53',
    '',
    'Array.from({length: 9007199254740991})',
  ),
  const SweepCase('Array.from dense', _dense, 'Array.from(D)'),
  const SweepCase('Array.from string', _s8, 'Array.from(S)'),
  const SweepCase('Array.of spread', _dense, 'Array.of.apply(null, D)'),
  const SweepCase('new Array length', '', 'new Array(4294967295).fill(1)'),
  const SweepCase('array spread sparse', _sparse, '[...A]'),
  const SweepCase('array spread dense', _dense, '[...D]'),
  const SweepCase('call spread', _dense, 'Math.max(...D.slice(0, 60000))'),
  const SweepCase('apply array-like', _like, 'Math.max.apply(null, L)'),
  const SweepCase('apply dense', _dense, 'Math.max.apply(null, D)'),
  const SweepCase('Reflect.apply', _dense, 'Reflect.apply(Math.max, null, D)'),
  const SweepCase('length = 0 dense', _dense, 'D.length = 0'),
  const SweepCase(
    'length = 0 sparse',
    'var A = []; A.length = 4294967295;'
        'for (var i = 0; i < 300000; i++) A[i * 9001] = 1;',
    'A.length = 5',
  ),
  const SweepCase(
    'reverse sparse 300k',
    'var A = []; for (var i = 0; i < 300000; i++) A[i * 9001] = 1;',
    'A.reverse()',
  ),
  const SweepCase('includes long strings', _longStrings, 'D.includes(V)'),
  const SweepCase('indexOf long strings', _longStrings, 'D.indexOf(V)'),
  const SweepCase('lastIndexOf long strings', _longStrings, 'D.lastIndexOf(V)'),
  const SweepCase('Map.get long strings', _longStrings, 'K.get(V)'),
  const SweepCase('sort strings', _strs, 'W.sort()'),
  const SweepCase('toSorted strings', _strs, 'W.toSorted()'),
  const SweepCase(
    'sort long equal strings',
    "var W = []; for (var i = 0; i < 200; i++) W.push('x'.repeat(200000) + i);",
    'W.sort()',
  ),
  const SweepCase(
    'sort ropes',
    "var W = []; var H = 'x'.repeat(${1 * _m});"
        'for (var i = 0; i < 9; i++) H = H + H;'
        'for (var i = 0; i < 8; i++) W.push(H + i);',
    'W.sort()',
  ),
  const SweepCase(
    'sort undefined',
    'var D = new Array(1500000).fill();',
    'D.sort()',
  ),
  const SweepCase(
    'flat nested',
    'var D = new Array(100000).fill(0); var N = new Array(1000).fill(D);',
    'N.flat()',
  ),
  const SweepCase(
    'flat empties',
    'var Z = []; Z.length = 4294967295; var N = [Z, Z, Z];',
    'N.flat()',
  ),
  const SweepCase('join strings', _strs, "W.join(',')"),
  const SweepCase(
    'join empty',
    'var D = new Array(3000000).fill();',
    "D.join('')",
  ),
  const SweepCase(
    'Array.fromAsync array-like',
    _like,
    'Array.fromAsync && Array.fromAsync(L)',
  ),

  // ---- typed arrays and buffers
  const SweepCase(
    'new Uint8Array(array-like)',
    '',
    'new Uint8Array({length: ${50 * _m}})',
  ),
  const SweepCase('new Float64Array(array)', _dense, 'new Float64Array(D)'),
  const SweepCase('new Uint8Array(size)', '', 'new Uint8Array(${60 * _m})'),
  const SweepCase('Uint8Array from Float64Array', _f64, 'new Uint8Array(T)'),
  const SweepCase(
    'Float32Array.set convert',
    '$_f64 var V = new Float32Array(T.length);',
    'V.set(T)',
  ),
  const SweepCase('typed set overlap', _u8, 'U.set(U.subarray(1), 0)'),
  const SweepCase('typed set array-like', _u8, 'U.set({length: ${28 * _m}})'),
  const SweepCase(
    'Uint8Array.from array-like',
    '',
    'Uint8Array.from({length: ${50 * _m}})',
  ),
  const SweepCase(
    'Uint8Array.of',
    _dense,
    'Uint8Array.of.apply(Uint8Array, D)',
  ),
  const SweepCase('ArrayBuffer.slice', _u8, 'U.buffer.slice(1)'),
  const SweepCase(
    'ArrayBuffer.resize',
    'var AB = new ArrayBuffer(1, {maxByteLength: ${50 * _m}});',
    'AB.resize(${50 * _m})',
  ),
  const SweepCase('ArrayBuffer.transfer', _u8, 'U.buffer.transfer(${29 * _m})'),
  const SweepCase(
    'Uint16Array.sort',
    'var V = new Uint16Array(${14 * _m}); for (var i = 0; i < V.length; i++) V[i] = i * 7919;',
    'V.sort()',
  ),
  const SweepCase(
    'BigInt64Array.sort',
    'var V = new BigInt64Array(${3 * _m}); var F = new Float64Array(V.buffer);'
        'for (var i = 0; i < F.length; i++) F[i] = (i * 7919) % 1000003;',
    'V.sort()',
  ),
  const SweepCase(
    'BigInt64Array.join',
    'var V = new BigInt64Array(${3 * _m}).fill(-5n);',
    "V.join('')",
  ),
  const SweepCase('Uint8Array.toHex', _u8, 'U.toHex && U.toHex()'),
  const SweepCase(
    'Uint8Array.toHex half',
    'var U = new Uint8Array(${20 * _m});',
    'U.toHex && U.toHex()',
  ),
  const SweepCase(
    'Uint8Array.toBase64',
    'var U = new Uint8Array(${24 * _m});',
    'U.toBase64 && U.toBase64()',
  ),
  const SweepCase(
    'Uint8Array.fromHex',
    "var S = 'ab'.repeat(${20 * _m});",
    'Uint8Array.fromHex && Uint8Array.fromHex(S)',
  ),
  const SweepCase(
    'Uint8Array.fromBase64',
    "var S = 'abcd'.repeat(${8 * _m});",
    'Uint8Array.fromBase64 && Uint8Array.fromBase64(S)',
  ),
  const SweepCase(
    'Uint8Array.fromBase64 spaces',
    "var S = ' '.repeat(${50 * _m});",
    'Uint8Array.fromBase64 && Uint8Array.fromBase64(S)',
  ),
  const SweepCase(
    'setFromHex',
    "var U = new Uint8Array(${20 * _m}), S = 'ab'.repeat(${20 * _m});",
    'U.setFromHex && U.setFromHex(S)',
  ),
  const SweepCase(
    'setFromBase64',
    "var U = new Uint8Array(${24 * _m}), S = 'abcd'.repeat(${8 * _m});",
    'U.setFromBase64 && U.setFromBase64(S)',
  ),
  const SweepCase(
    'Atomics',
    _u8,
    "typeof Atomics === 'undefined' ? 0 : Atomics.notify(new Int32Array(8), 0)",
  ),
  const SweepCase('DataView', _u8, 'new DataView(U.buffer).getFloat64(8)'),

  // ---- strings, other forms
  const SweepCase(
    'indexOf quadratic',
    "var S = 'a'.repeat(${28 * _m}), N = 'a'.repeat(${14 * _m}) + 'b';",
    'S.indexOf(N)',
  ),
  const SweepCase(
    'lastIndexOf quadratic',
    "var S = 'a'.repeat(${28 * _m}), N = 'b' + 'a'.repeat(${14 * _m});",
    'S.lastIndexOf(N)',
  ),
  const SweepCase(
    'includes quadratic wide',
    "var S = '\\u4e00'.repeat(${8 * _m}), N = '\\u4e00'.repeat(${4 * _m}) + 'b';",
    'S.includes(N)',
  ),
  const SweepCase(
    'split quadratic',
    "var S = 'a'.repeat(${28 * _m}), N = 'a'.repeat(${14 * _m}) + 'b';",
    'S.split(N)',
  ),
  const SweepCase(
    'replaceAll quadratic',
    "var S = 'a'.repeat(${28 * _m}), N = 'a'.repeat(${14 * _m}) + 'b';",
    "S.replaceAll(N, '')",
  ),
  const SweepCase(
    'replace dollar',
    "var S = 'x', N = '\$\$'.repeat(${20 * _m});",
    'S.replace(S, N)',
  ),
  const SweepCase(
    'replace dollar text',
    "var S = 'x', N = 'ab'.repeat(${20 * _m});",
    'S.replace(S, N)',
  ),
  const SweepCase(
    'String.raw',
    '',
    'String.raw({raw: {length: 9007199254740991}})',
  ),
  const SweepCase('String.raw wide', _s8, 'String.raw({raw: [S, S]})'),
  const SweepCase(
    'fromCharCode apply',
    _dense,
    'String.fromCharCode.apply(null, D.slice(0, 60000))',
  ),
  const SweepCase(
    'fromCodePoint apply',
    _dense,
    'String.fromCodePoint.apply(null, D.slice(0, 60000))',
  ),
  const SweepCase(
    'equality',
    "$_s8 var V = 'x'.repeat(${28 * _m});",
    'S === V',
  ),
  const SweepCase('less than', "$_s8 var V = 'x'.repeat(${28 * _m});", 'S < V'),
  const SweepCase('rope equality', _rope, 'R === Q'),
  const SweepCase('rope less than', _rope, 'R < Q'),
  const SweepCase('rope charAt', _rope, 'R.charAt(268435456)'),
  const SweepCase('rope localeCompare', _rope, 'R.localeCompare(Q)'),
  const SweepCase('rope key', _rope, '({})[R]'),
  const SweepCase('rope Object.is', _rope, 'Object.is(R, Q)'),
  const SweepCase('rope Map key', _rope, 'new Map([[R, 1]]).get(Q)'),
  const SweepCase('rope JSON', _rope, 'JSON.stringify(R)'),
  const SweepCase(
    'rope flatten',
    "var R = ''; for (var i = 0; i < 400000; i++) R = R + 'abcdefghi' + i;",
    'R.charCodeAt(5)',
  ),
  const SweepCase(
    'rope flatten one',
    "$_s8 var R = S + 'y' + S.slice(0, 1000);",
    'R.indexOf("q")',
  ),
  const SweepCase('key from string', _s8, '({})[S]'),
  const SweepCase('Map key from string', _s8, 'new Map([[S, 1]]).get(S)'),
  const SweepCase('Symbol.for', _s8, 'Symbol.for(S)'),
  const SweepCase('Symbol', _s8, 'Symbol(S)'),
  const SweepCase('string spread', _s8, '[...S]'),
  const SweepCase(
    'normalize combining',
    "var S = '\\u0301\\u0316'.repeat(${2 * _m});",
    "S.normalize('NFD')",
  ),
  const SweepCase(
    'normalize combining NFC',
    "var S = 'a' + '\\u0316\\u0301'.repeat(${2 * _m});",
    'S.normalize()',
  ),
  const SweepCase(
    'normalize expanding',
    "var S = '\\ufdfa'.repeat(${1 * _m});",
    "S.normalize('NFKD')",
  ),
  const SweepCase(
    'normalize hangul',
    "var S = '\\uac01'.repeat(${2 * _m});",
    "S.normalize('NFD')",
  ),
  const SweepCase(
    'localeCompare wide',
    "var S = '\\uac01'.repeat(${2 * _m});",
    'S.localeCompare(S + "a")',
  ),
  const SweepCase(
    'toUpperCase expanding',
    "var S = '\\u00df'.repeat(${20 * _m});",
    'S.toUpperCase()',
  ),
  const SweepCase(
    'toLowerCase sigma',
    "var S = '\\u03a3'.repeat(${8 * _m});",
    'S.toLowerCase()',
  ),
  const SweepCase(
    'toLowerCase sigma run',
    "var S = ('\\u03a3' + '\\u0345'.repeat(2000)).repeat(2000);",
    'S.toLowerCase()',
  ),
  const SweepCase('trim spaces', "var S = ' '.repeat(${50 * _m});", 'S.trim()'),
  const SweepCase(
    'trimEnd spaces',
    "var S = 'x' + ' '.repeat(${50 * _m});",
    'S.trimEnd()',
  ),
  const SweepCase('escape', "var S = '%'.repeat(${14 * _m});", 'escape(S)'),
  const SweepCase(
    'unescape',
    "var S = '%41'.repeat(${8 * _m});",
    'unescape(S)',
  ),
  const SweepCase(
    'encodeURIComponent',
    "var S = '\\u4e00'.repeat(${2 * _m});",
    'encodeURIComponent(S)',
  ),
  const SweepCase('encodeURI', _s8, 'encodeURI(S)'),
  const SweepCase(
    'decodeURIComponent',
    "var S = '%41'.repeat(${8 * _m});",
    'decodeURIComponent(S)',
  ),
  const SweepCase(
    'btoa',
    "typeof btoa; var S = 'x'.repeat(${20 * _m});",
    "typeof btoa === 'function' && btoa(S)",
  ),
  const SweepCase(
    'atob',
    "var S = 'abcd'.repeat(${8 * _m});",
    "typeof atob === 'function' && atob(S)",
  ),
  const SweepCase('createHTML', _s8, "S.anchor ? S.anchor('x') : 0"),
  const SweepCase(
    'createHTML quotes',
    "var S = '\"'.repeat(${8 * _m});",
    "S.anchor ? 'x'.anchor(S) : 0",
  ),
  const SweepCase('template', _s8, r'`${S}a${S.length}`.charCodeAt(3)'),

  // ---- numbers
  const SweepCase('Number()', "var S = '1'.repeat(${28 * _m});", 'Number(S)'),
  const SweepCase(
    'Number() spaces',
    "var S = ' '.repeat(${28 * _m});",
    'Number(S)',
  ),
  const SweepCase(
    'Number() hex',
    "var S = '0x' + 'f'.repeat(${28 * _m});",
    'Number(S)',
  ),
  const SweepCase(
    'Number() fraction',
    "var S = '0.' + '0'.repeat(${28 * _m}) + '1';",
    'Number(S)',
  ),
  const SweepCase('parseInt', "var S = '1'.repeat(${28 * _m});", 'parseInt(S)'),
  const SweepCase(
    'parseInt radix',
    "var S = 'z'.repeat(${28 * _m});",
    'parseInt(S, 36)',
  ),
  const SweepCase(
    'parseFloat',
    "var S = '1'.repeat(${28 * _m});",
    'parseFloat(S)',
  ),
  const SweepCase(
    'parseFloat spaces',
    "var S = '\\u3000'.repeat(${14 * _m});",
    'parseFloat(S)',
  ),
  const SweepCase('toString radix', '', '(1.7976931348623157e308).toString(2)'),
  const SweepCase(
    'Math.hypot apply',
    _dense,
    'Math.hypot.apply(null, D.slice(0, 60000))',
  ),
  const SweepCase(
    'Math.sumPrecise',
    _dense,
    'Math.sumPrecise && Math.sumPrecise(D)',
  ),

  // ---- BigInt
  const SweepCase('BigInt mul', _big, 'B * B'),
  const SweepCase('BigInt mul half', _big, 'C * C'),
  const SweepCase('BigInt div', _big, 'B / C'),
  const SweepCase('BigInt mod', _big, 'B % C'),
  const SweepCase('BigInt pow', '', '3n ** 600000n'),
  const SweepCase('BigInt toString', _big, 'B.toString()'),
  const SweepCase('BigInt toString 3', _big, 'B.toString(3)'),
  const SweepCase('BigInt toString 16', _big, 'B.toString(16)'),
  const SweepCase('BigInt toLocaleString', _big, 'B.toLocaleString()'),
  const SweepCase('BigInt parse', "var S = '9'.repeat(300000);", 'BigInt(S)'),
  const SweepCase(
    'BigInt parse too long',
    "var S = '9'.repeat(${28 * _m});",
    'BigInt(S)',
  ),
  const SweepCase(
    'BigInt parse zeros',
    "var S = '0'.repeat(${28 * _m});",
    'BigInt(S)',
  ),
  const SweepCase(
    'BigInt parse hex',
    "var S = '0x' + 'f'.repeat(250000);",
    'BigInt(S)',
  ),
  const SweepCase('BigInt shift', _big, '(B << 40000n) >> 7n'),
  const SweepCase('BigInt asUintN', _big, 'BigInt.asUintN(999999, -B)'),
  const SweepCase(
    'BigInt add loop',
    _big,
    '(function(){var x=B;for(;;)x=(x^C)+1n;})()',
  ),
  const SweepCase(
    'BigInt compare string',
    "$_big var S = '9'.repeat(300000);",
    'B < S',
  ),

  // ---- JSON
  const SweepCase(
    'JSON.parse array',
    "var S = '[' + '1,'.repeat(3000000) + '1]';",
    'JSON.parse(S)',
  ),
  const SweepCase(
    'JSON.parse spaces',
    "var S = ' '.repeat(${28 * _m}) + '1';",
    'JSON.parse(S)',
  ),
  const SweepCase(
    'JSON.parse string',
    "var S = '\"' + 'x'.repeat(${14 * _m}) + '\"';",
    'JSON.parse(S)',
  ),
  const SweepCase(
    'JSON.parse escapes',
    "var S = '\"' + '\\\\u4e00'.repeat(${2 * _m}) + '\"';",
    'JSON.parse(S)',
  ),
  const SweepCase(
    'JSON.parse number',
    "var S = '1'.repeat(${28 * _m});",
    'JSON.parse(S)',
  ),
  const SweepCase(
    'JSON.parse objects',
    "var S = '[' + '{\"a\":1},'.repeat(400000) + '1]';",
    'JSON.parse(S)',
  ),
  const SweepCase(
    'JSON.parse keys',
    "var S = '{'; for (var i = 0; i < 300000; i++) S += '\"k' + i + '\":1,'; S += '\"z\":1}';",
    'JSON.parse(S)',
  ),
  const SweepCase(
    'JSON.parse reviver',
    "var S = '[' + '1,'.repeat(500000) + '1]';",
    'JSON.parse(S, Number)',
  ),
  const SweepCase('JSON.stringify dense', _dense, 'JSON.stringify(D)'),
  const SweepCase('JSON.stringify sparse', _sparse, 'JSON.stringify(A)'),
  const SweepCase('JSON.stringify string', _s8, 'JSON.stringify(S)'),
  const SweepCase(
    'JSON.stringify escapes',
    "var S = '\\u0001'.repeat(${5 * _m});",
    'JSON.stringify(S)',
  ),
  const SweepCase(
    'JSON.stringify surrogates',
    "var S = '\\ud800'.repeat(${4 * _m});",
    'JSON.stringify(S)',
  ),
  const SweepCase(
    'JSON.stringify objects',
    'var O = {}; for (var i = 0; i < 300000; i++) O["k" + i] = i;',
    'JSON.stringify(O)',
  ),
  const SweepCase(
    'JSON.stringify undefined props',
    'var O = {}; for (var i = 0; i < 300000; i++) O["k" + i] = undefined;',
    'JSON.stringify(O)',
  ),
  const SweepCase(
    'JSON.stringify replacer list',
    '$_strs var O = {a: 1};',
    'JSON.stringify([O, O, O], W)',
  ),
  const SweepCase(
    'JSON.stringify replacer long',
    'var O = {};',
    'JSON.stringify(O, Object.assign([], {length: 4294967295}))',
  ),
  const SweepCase(
    'JSON.stringify indent',
    'var O = 1; for (var i = 0; i < 900; i++) O = [O]; var N = new Array(200).fill(O);',
    'JSON.stringify(N, null, 10)',
  ),
  const SweepCase(
    'JSON.stringify proxy array',
    'var P = new Proxy([], {get(t, k) { return k === "length" ? 9007199254740991 : 1; }});',
    'JSON.stringify(P)',
  ),
  const SweepCase(
    'JSON.rawJSON',
    "var S = '\"' + 'x'.repeat(${14 * _m}) + '\"';",
    'JSON.rawJSON && JSON.rawJSON(S)',
  ),

  // ---- Map, Set, WeakMap
  const SweepCase('Map ctor', _pairs, 'new Map(E)'),
  const SweepCase('Set ctor', _dense, 'new Set(D.slice(0, 500000))'),
  const SweepCase('Set.clear', _set, 'X.clear()'),
  const SweepCase('Set.forEach', _set, 'X.forEach(Boolean)'),
  const SweepCase('Set spread', _set, '[...X]'),
  const SweepCase('Set.union', _set, 'X.union && X.union(Y)'),
  const SweepCase(
    'Set.intersection',
    _set,
    'X.intersection && X.intersection(Y)',
  ),
  const SweepCase('Set.difference', _set, 'X.difference && X.difference(Y)'),
  const SweepCase(
    'Set.symmetricDifference',
    _set,
    'X.symmetricDifference && X.symmetricDifference(Y)',
  ),
  const SweepCase('Set.isSubsetOf', _set, 'X.isSubsetOf && X.isSubsetOf(Y)'),
  const SweepCase(
    'Set.isSupersetOf',
    _set,
    'X.isSupersetOf && X.isSupersetOf(Y)',
  ),
  const SweepCase(
    'Set.isDisjointFrom',
    'var X = new Set(), Z = new Set();'
        'for (var i = 0; i < 200000; i++) { X.add(i); Z.add(-1 - i); }',
    'X.isDisjointFrom && X.isDisjointFrom(Z)',
  ),
  const SweepCase(
    'Set.isSubsetOf set-like',
    _set,
    'X.isSubsetOf && X.isSubsetOf({size: 1e9, has: Number.isFinite, keys: Boolean})',
  ),
  const SweepCase(
    'Map.groupBy',
    _dense,
    'Map.groupBy && Map.groupBy(D, Boolean)',
  ),
  const SweepCase(
    'Object.groupBy',
    _dense,
    'Object.groupBy && Object.groupBy(D, Boolean)',
  ),
  const SweepCase(
    'Map colliding int keys',
    'var X = new Map();',
    '(function(){for(var i=0;i<400000;i++)X.set(i*4096|0,i);for(;;)X.get(5<<12);})()',
  ),
  const SweepCase(
    'Map colliding float keys',
    'var X = new Map();',
    '(function(){for(var i=1;;i++)X.set(i*4294967296,i);})()',
  ),
  const SweepCase(
    'Map deleted while iterated',
    'var X = new Map(); for (var i = 0; i < 300000; i++) X.set(i, i);',
    '(function(){var it=X.keys();it.next();for(var i=0;i<299999;i++)X.delete(i);return it.next()})()',
  ),
  const SweepCase(
    'object colliding keys',
    'var O = {};',
    '(function(){for(var i=1;;i++)O[i*65536]=i;})()',
  ),

  // ---- Object and Reflect
  const SweepCase(
    'Object.keys',
    'var O = {}; for (var i = 0; i < 400000; i++) O["k" + i] = i;',
    'Object.keys(O)',
  ),
  const SweepCase(
    'Object.keys int',
    'var O = {}; for (var i = 0; i < 400000; i++) O[(i * 7919) % 400000 * 3] = i;',
    'Object.keys(O)',
  ),
  const SweepCase('Object.keys dense', _dense, 'Object.keys(D)'),
  const SweepCase('Object.keys string', _s8, 'Object.keys(S)'),
  const SweepCase('Object.keys typed', _u8, 'Object.keys(U)'),
  const SweepCase(
    'Object.keys typed small',
    'var U = new Uint8Array(2000000);',
    'Object.keys(U)',
  ),
  const SweepCase('Object.entries', _strs, 'Object.entries(W)'),
  const SweepCase('Object.values', _dense, 'Object.values(D)'),
  const SweepCase('Object.assign', _dense, 'Object.assign({}, D)'),
  const SweepCase(
    'Object.assign props',
    'var O = {}; for (var i = 0; i < 200000; i++) O["k" + i] = i;',
    'Object.assign({}, O)',
  ),
  const SweepCase(
    'object spread',
    'var O = {}; for (var i = 0; i < 200000; i++) O["k" + i] = i;',
    '({...O})',
  ),
  const SweepCase(
    'object rest',
    'var O = {}; for (var i = 0; i < 200000; i++) O["k" + i] = i;',
    '(function(){var {k1, ...r} = O; return r;})()',
  ),
  const SweepCase(
    'for in',
    'var O = {}; for (var i = 0; i < 200000; i++) O["k" + i] = i;',
    '(function(){for (var k in O) return k;})()',
  ),
  const SweepCase(
    'for in inherited',
    'var O = {}; for (var i = 0; i < 200000; i++) O["k" + i] = i; var I = Object.create(O); I.a = 1;',
    '(function(){for (var k in I) return k;})()',
  ),
  const SweepCase('Object.fromEntries', _pairs, 'Object.fromEntries(E)'),
  const SweepCase(
    'Object.freeze',
    'var O = {}; for (var i = 0; i < 200000; i++) O["k" + i] = i;',
    'Object.freeze(O)',
  ),
  const SweepCase(
    'Object.freeze dense',
    'var D = []; for (var i = 0; i < 300000; i++) D.push(i);',
    'Object.freeze(D)',
  ),
  const SweepCase(
    'Object.isFrozen',
    'var O = {}; for (var i = 0; i < 200000; i++) O["k" + i] = i; Object.freeze(O);',
    'Object.isFrozen(O)',
  ),
  const SweepCase(
    'Object.getOwnPropertyDescriptors',
    'var O = {}; for (var i = 0; i < 60000; i++) O["k" + i] = i;',
    'Object.getOwnPropertyDescriptors(O)',
  ),
  const SweepCase(
    'Object.defineProperties',
    'var O = {}; for (var i = 0; i < 60000; i++) O["k" + i] = {value: 1};',
    'Object.defineProperties({}, O)',
  ),
  const SweepCase('Reflect.ownKeys', _dense, 'Reflect.ownKeys(D)'),
  const SweepCase(
    'proxy ownKeys',
    'var K = []; for (var i = 0; i < 60000; i++) K.push("k" + i); var P = new Proxy({}, {ownKeys(){return K}});',
    'Reflect.ownKeys(P)',
  ),
  const SweepCase(
    'proxy ownKeys long',
    'var K = {length: 4294967295}; var P = new Proxy({}, {ownKeys(){return K}});',
    'Reflect.ownKeys(P)',
  ),
  const SweepCase(
    'proxy ownKeys frozen',
    'var O = {}; for (var i = 0; i < 40000; i++) O["k" + i] = 1; Object.preventExtensions(O);'
        'var K = Object.keys(O).reverse(); var P = new Proxy(O, {ownKeys(){return K}});',
    'Reflect.ownKeys(P)',
  ),
  const SweepCase(
    'long prototype chain',
    'var O = {}; for (var i = 0; i < 150000; i++) O = Object.create(O);',
    '(function(){for(;;)O.zz;})()',
  ),
  const SweepCase(
    'long prototype instanceof',
    'var O = {}; for (var i = 0; i < 150000; i++) O = Object.create(O);',
    '(function(){for(;;)O instanceof Map;})()',
  ),
  const SweepCase(
    'setPrototypeOf long chain',
    'var O = {}; for (var i = 0; i < 150000; i++) O = Object.create(O);',
    '(function(){for(;;)Object.setPrototypeOf({}, O);})()',
  ),
  const SweepCase(
    'for in long chain',
    'var O = {}; for (var i = 0; i < 150000; i++) O = Object.create(O);',
    '(function(){for(var k in O);})()',
  ),
  const SweepCase(
    'proxy chain',
    'var O = {}; for (var i = 0; i < 1000; i++) O = new Proxy(O, {});',
    '(function(){for(;;)O.zz;})()',
  ),
  const SweepCase(
    'bound chain',
    'var F = Boolean; for (var i = 0; i < 300; i++) F = F.bind(null, 1);',
    '(function(){for(;;)F();})()',
  ),
  const SweepCase(
    'bind many args',
    _dense,
    'Boolean.bind.apply(Boolean, D.slice(0, 60000))',
  ),
  const SweepCase(
    'drop a big graph',
    'var N = []; for (var i = 0; i < 350000; i++) N.push({});',
    'N = null',
  ),
  const SweepCase(
    'drop a linked list',
    'var N = null; for (var i = 0; i < 500000; i++) N = {n: N};',
    'N = null',
  ),
  const SweepCase(
    'garbage cycles',
    '',
    '(function(){for(;;){var a={},b={a:a};a.b=b;}})()',
  ),

  // ---- iterators
  const SweepCase(
    'Iterator.toArray',
    _dense,
    'D.values().toArray && D.values().toArray()',
  ),
  const SweepCase(
    'Iterator.drop',
    _sparse,
    'A.values().drop && A.values().drop(4294967290).next()',
  ),
  const SweepCase(
    'Iterator.reduce',
    _sparse,
    'A.values().reduce && A.values().reduce(Math.max)',
  ),
  const SweepCase(
    'Iterator.some',
    _sparse,
    'A.values().some && A.values().some(Boolean.bind(null, 0))',
  ),
  const SweepCase(
    'Iterator.forEach',
    _sparse,
    'A.values().forEach && A.values().forEach(Boolean)',
  ),
  const SweepCase(
    'Iterator.find',
    _sparse,
    'A.values().find && A.values().find(Number.isNaN)',
  ),
  const SweepCase(
    'Iterator.every',
    _sparse,
    'A.values().every && A.values().every(Object.is.bind(null, undefined))',
  ),
  const SweepCase(
    'Iterator.filter',
    _sparse,
    'A.values().filter && A.values().filter(Number.isNaN).next()',
  ),
  const SweepCase(
    'Iterator.flatMap',
    _sparse,
    'A.values().flatMap && A.values().flatMap(Array.of.bind(null)).toArray()',
  ),
  const SweepCase(
    'Iterator.includes',
    _sparse,
    'A.values().includes && A.values().includes(9)',
  ),
  const SweepCase(
    'Iterator.join',
    _sparse,
    'A.values().join && A.values().join("")',
  ),
  const SweepCase(
    'Iterator.concat',
    _sparse,
    'typeof Iterator !== "undefined" && Iterator.concat && Iterator.concat(A, A).toArray()',
  ),
  const SweepCase(
    'destructure rest',
    _sparse,
    '(function(){var [a, ...r] = A; return r;})()',
  ),
  const SweepCase(
    'yield star',
    _sparse,
    '(function(){function* g(){yield* A}; for (var x of g());})()',
  ),

  // ---- RegExp
  const SweepCase(
    'RegExp backtrack',
    "var S = 'a'.repeat(40);",
    '/(a+)+b/.test(S)',
  ),
  const SweepCase('RegExp miss', _s8, '/q/.test(S)'),
  const SweepCase('RegExp miss ignoreCase', _s8, '/q/i.test(S)'),
  const SweepCase('RegExp miss unicode', _s16, '/q/u.test(S)'),
  const SweepCase('RegExp greedy', _s8, r'/x*$/.test(S)'),
  const SweepCase(
    'RegExp greedy quadratic',
    "var S = 'x'.repeat(2000000);",
    '/x*q/.test(S)',
  ),
  const SweepCase('RegExp class', _s8, r'/[^\w]/.test(S)'),
  const SweepCase(
    'RegExp backreference',
    "var S = 'x'.repeat(${8 * _m});",
    r'/^(x*)\1q/.test(S)',
  ),
  const SweepCase(
    'RegExp lookbehind',
    "var S = 'x'.repeat(200000);",
    r'/(?<=y.*)x/.test(S)',
  ),
  const SweepCase(
    'RegExp split',
    "var S = 'x'.repeat(${4 * _m});",
    'S.split(/y/)',
  ),
  const SweepCase(
    'RegExp split each',
    "var S = 'x'.repeat(${4 * _m});",
    'S.split(/x/)',
  ),
  const SweepCase(
    'RegExp match all',
    "var S = 'x'.repeat(${4 * _m});",
    'S.match(/x/g)',
  ),
  const SweepCase(
    'RegExp replace fn',
    "var S = 'x'.repeat(${4 * _m});",
    'S.replace(/x/g, Boolean)',
  ),
  const SweepCase(
    'RegExp replace dollar',
    "var S = 'x'.repeat(1000), N = '\$&'.repeat(1000000);",
    'S.replace(/x/g, N)',
  ),
  const SweepCase(
    'RegExp compile long',
    "var S = 'a'.repeat(${4 * _m});",
    'new RegExp(S)',
  ),
  const SweepCase(
    'RegExp compile alternatives',
    "var S = 'a|'.repeat(${2 * _m});",
    'new RegExp(S)',
  ),
  const SweepCase(
    'RegExp compile class',
    "var S = '['; for (var i = 0; i < 60000; i++) S += String.fromCharCode(i * 7919 % 50000 + 200); S += ']';",
    'new RegExp(S)',
  ),
  const SweepCase(
    'RegExp compile class sorted',
    "var S = '['; for (var i = 100; i < 30000; i++) S += String.fromCharCode(i * 2); S += ']';",
    'new RegExp(S)',
  ),
  const SweepCase(
    'RegExp compile class i',
    "var S = '['; for (var i = 100; i < 30000; i++) S += String.fromCharCode(i * 2); S += ']';",
    'new RegExp(S, "iu")',
  ),
  const SweepCase(
    'RegExp compile many classes',
    r"var S = '\\w'.repeat(500000);",
    'new RegExp(S, "iu")',
  ),
  const SweepCase(
    'RegExp compile properties',
    r"var S = '\\p{L}'.repeat(3000);",
    'new RegExp(S, "iu")',
  ),
  const SweepCase(
    'RegExp compile captures',
    "var S = '(a)'.repeat(250);",
    '(function(){for(;;)new RegExp(S);})()',
  ),
  const SweepCase(
    'RegExp compile named',
    "var S = ''; for (var i = 0; i < 250; i++) S += '(?<n' + i + '>a)';",
    '(function(){for(;;)new RegExp(S);})()',
  ),
  const SweepCase(
    'RegExp compile nested',
    "var S = 'a'; for (var i = 0; i < 200; i++) S = '(?:' + S + ')*';",
    '(function(){for(;;)new RegExp(S);})()',
  ),
  const SweepCase(
    'RegExp compile lookbehind refs',
    r"var S = '(?:\\k<x>)'.repeat(100000);",
    'new RegExp(S, "u")',
  ),
  const SweepCase(
    'RegExp compile paren search',
    r"var S = '\\9'.repeat(4000) + '(a'.repeat(100);",
    'new RegExp(S)',
  ),
  const SweepCase(
    'RegExp compile octal refs',
    r"var S = '\\200'.repeat(30000);",
    'new RegExp(S)',
  ),
  const SweepCase(
    'RegExp.escape',
    "var S = '.'.repeat(${14 * _m});",
    'RegExp.escape && RegExp.escape(S)',
  ),
  const SweepCase(
    'RegExp source',
    "var X = new RegExp('/'.repeat(${4 * _m}));",
    'X.source',
  ),

  // ---- Date, eval, Function, errors, promises
  const SweepCase(
    'Date.parse',
    "var S = '1'.repeat(${28 * _m});",
    'Date.parse(S)',
  ),
  const SweepCase(
    'Date.parse spaces',
    "var S = ' '.repeat(${28 * _m});",
    'Date.parse(S)',
  ),
  const SweepCase(
    'Date.parse parens',
    "var S = '('.repeat(${28 * _m});",
    'Date.parse(S)',
  ),
  const SweepCase(
    'Date toString',
    '',
    '(function(){for(;;)new Date(8.64e15).toString();})()',
  ),
  const SweepCase(
    'Date local',
    '',
    '(function(){for(var i=0;;i+=1e7)new Date(i).getHours();})()',
  ),
  const SweepCase(
    'eval comment',
    "var S = '/*' + ' '.repeat(${28 * _m}) + '*/1';",
    '(0, eval)(S)',
  ),
  const SweepCase(
    'eval statements',
    "var S = 'a;'.repeat(1000000);",
    '(0, eval)("var a;" + S)',
  ),
  const SweepCase(
    'eval expression',
    "var S = '1' + '+a'.repeat(1000000);",
    '(0, eval)("var a;" + S)',
  ),
  const SweepCase(
    'eval string',
    "var S = '\"' + 'x'.repeat(${8 * _m}) + '\"';",
    '(0, eval)(S)',
  ),
  const SweepCase(
    'eval array',
    "var S = '[' + '1,'.repeat(1000000) + ']';",
    '(0, eval)(S)',
  ),
  const SweepCase(
    'eval functions',
    "var S = 'function a(){}'.repeat(60000);",
    '(0, eval)(S)',
  ),
  const SweepCase(
    'eval variables',
    "var S = '(function(){'; for (var i = 0; i < 30000; i++) S += 'var v' + i + '=' + i + ';'; S += '})()';",
    '(0, eval)(S)',
  ),
  const SweepCase(
    'eval lets',
    "var S = '{'; for (var i = 0; i < 30000; i++) S += 'let v' + i + '=' + i + ';'; S += '}';",
    '(0, eval)(S)',
  ),
  const SweepCase(
    'eval closures',
    "var S = '(function(){'; for (var i = 0; i < 10000; i++) S += 'var v' + i + ';'; S += 'return function(){'; for (var i = 0; i < 10000; i++) S += 'v' + i + ';'; S += '}})()';",
    '(0, eval)(S)',
  ),
  const SweepCase(
    'eval labels',
    "var S = ''; for (var i = 0; i < 60000; i++) S += 'if(a)a;'; ",
    '(0, eval)("var a;" + S)',
  ),
  const SweepCase(
    'eval global vars',
    "var S = ''; for (var i = 0; i < 20000; i++) S += 'var v' + i + ';';",
    '(0, eval)(S)',
  ),
  const SweepCase(
    'eval arrow lookahead',
    "var S = '('.repeat(1500) + 'a' + ')'.repeat(1500);",
    '(function(){for(;;)(0, eval)("var a;" + S);})()',
  ),
  const SweepCase(
    'eval template',
    "var S = '`' + '\${1}'.repeat(400000) + '`';",
    '(0, eval)(S)',
  ),
  const SweepCase(
    'eval regexp',
    "var S = '/' + 'a'.repeat(${4 * _m}) + '/';",
    '(0, eval)(S)',
  ),
  const SweepCase(
    'eval switch',
    "var S = 'switch(1){'; for (var i = 2; i < 100000; i++) S += 'case ' + i + ':'; S += '}';",
    '(0, eval)(S)',
  ),
  const SweepCase(
    'eval object',
    "var S = '({'; for (var i = 0; i < 100000; i++) S += 'k' + i + ':1,'; S += '})';",
    '(0, eval)(S)',
  ),
  const SweepCase(
    'eval class',
    "var S = '(class{'; for (var i = 0; i < 20000; i++) S += 'm' + i + '(){}'; S += '})';",
    '(0, eval)(S)',
  ),
  const SweepCase(
    'eval private names',
    "var S = '(class{'; for (var i = 0; i < 8000; i++) S += '#m' + i + '=1;'; S += '})';",
    '(0, eval)(S)',
  ),
  const SweepCase(
    'Function args',
    "var K = []; for (var i = 0; i < 60000; i++) K.push('a' + i);",
    'Function(K.join(","), "")',
  ),
  const SweepCase(
    'Function.toString',
    "var X = Function('/*' + 'x'.repeat(${20 * _m}) + '*/');",
    'X.toString()',
  ),
  const SweepCase('Error message', _s8, 'new Error(S).toString()'),
  const SweepCase(
    'Error stack lines',
    "var S = '\\n'.repeat(${8 * _m}) + 'throw new Error(1)';",
    '(function(){try{(0, eval)(S)}catch(e){return e.stack}})()',
  ),
  const SweepCase('AggregateError', _dense, 'new AggregateError(D)'),
  const SweepCase(
    'Promise.all',
    'var D = new Array(60000).fill(0);',
    'Promise.all(D)',
  ),
  const SweepCase('Promise.race', _sparse, 'Promise.race(A)'),
  const SweepCase(
    'performance',
    '',
    "typeof performance === 'undefined' ? 0 : performance.now()",
  ),

  // ---- more hostile inputs
  const SweepCase(
    'RegExp compile lookbehind',
    "var S = '(?<=' + 'a'.repeat(300000) + ')b';",
    'new RegExp(S)',
  ),
  const SweepCase(
    'RegExp compile named refs',
    r"var S = '(?<n>a)' + 'a'.repeat(100000) + '\\k<n>'.repeat(100000);",
    'new RegExp(S)',
  ),
  const SweepCase(
    'RegExp compile class strings',
    r"var S = '['; for (var i = 0; i < 60000; i++) S += '\\q{ab' + i + '}'; S += ']';",
    "new RegExp(S, 'v')",
  ),
  const SweepCase(
    'RegExp compile class escapes',
    r"var S = '[' + '\\w\\W\\s'.repeat(300000) + ']';",
    "new RegExp(S, 'iu')",
  ),
  const SweepCase(
    'eval strict args',
    "var K = []; for (var i = 0; i < 60000; i++) K.push('a' + i);"
        "var S = '(function(' + K.join() + '){\"use strict\"})';",
    '(0, eval)(S)',
  ),
  const SweepCase(
    'eval captured by eval',
    "var S = '(function(){'; for (var i = 0; i < 60000; i++) S += 'var v' + i + ';';"
        "S += 'return function(){return eval(1)}})()';",
    '(0, eval)(S)',
  ),
  const SweepCase(
    'eval captured twice',
    "var S = '(function(){'; for (var i = 0; i < 60000; i++) S += 'let v' + i + '=1;';"
        "S += 'return function(){return function(){return eval(1)}}})()';",
    '(0, eval)(S)',
  ),
  const SweepCase(
    'eval identifier',
    "var S = 'var ' + 'x'.repeat(${14 * _m});",
    '(0, eval)(S)',
  ),
  const SweepCase(
    'eval look-ahead spaces',
    "var S = 'let' + ' '.repeat(${28 * _m}) + 'a';",
    '(0, eval)(S)',
  ),
  const SweepCase(
    'eval look-ahead comment',
    "var S = 'async/*' + 'x'.repeat(${28 * _m}) + '*/';",
    '(0, eval)(S)',
  ),
  const SweepCase(
    'eval number',
    "var S = '1'.repeat(${28 * _m});",
    '(0, eval)(S)',
  ),
  const SweepCase(
    'eval scopes',
    "var S = '{let a;'.repeat(700) + 'b=1;'.repeat(300000) + '}'.repeat(700);",
    '(0, eval)(S)',
  ),
  const SweepCase(
    'Date.parse digits',
    "var S = '1'.repeat(${28 * _m});",
    'Date.parse(S)',
  ),
  const SweepCase(
    'key longest',
    "var S = 'x'.repeat(${56 * _m}), O = {};",
    'O[S]',
  ),
  const SweepCase(
    'JSON.parse number long fraction',
    "var S = '0.' + '1'.repeat(${28 * _m});",
    'JSON.parse(S)',
  ),
  const SweepCase(
    'JSON.parse number exponent',
    "var S = '1e' + '1'.repeat(${28 * _m});",
    'JSON.parse(S)',
  ),
  const SweepCase(
    'JSON.parse same keys',
    "var S = '{' + '\"a\":1,'.repeat(${3 * _m}) + '\"a\":1}';",
    'JSON.parse(S)',
  ),
  const SweepCase(
    'WeakMap',
    'var A = []; for (var i = 0; i < 100000; i++) A.push({});',
    'A.reduce(function(m, o){return m.set(o, 1)}, new WeakMap())',
  ),
  const SweepCase(
    'WeakRef many',
    'var O = {}, A = [];',
    '(function(){for(;;)new WeakMap().set(O, 1);})()',
  ),
  const SweepCase(
    'symbols',
    '',
    "(function(){var a = []; for(;;)a.push(Symbol('a'));})()",
  ),

  // ---- loops of medium calls (the interpreter polls every 10,000 loop
  // iterations: the calls themselves must count)
  for (final MapEntry(:key, :value) in _loops.entries)
    SweepCase('loop $key', _loopSetup, '(function(){for(;;)$value;})()'),
];

const _loopSetup =
    "var S = 'x'.repeat(${1 * _m}), V = 'x'.repeat(${1 * _m}), Z = '\\u4e00'.repeat(${1 * _m});"
    'var D = new Array(100000).fill(1), U = new Uint8Array(${1 * _m}), T = new Float64Array(100000);'
    'var M = new Set(D.map(function (_, i) { return i; }));'
    "var J = '[' + '1,'.repeat(100000) + '1]';"
    'var O = {}; for (var i = 0; i < 20000; i++) O["k" + i] = i;'
    'var B = (1n << 30000n) - 1n; var W = D.map(function (_, i) { return "k" + i; });';

const Map<String, String> _loops = {
  'repeat': "'x'.repeat(${2 * _m})",
  'padEnd': "'x'.padEnd(${2 * _m})",
  'indexOf': "S.indexOf('q')",
  'indexOf wide': "Z.indexOf('q')",
  'lastIndexOf': "S.lastIndexOf('q')",
  'equality': 'S === V',
  'less than': 'S < V',
  'slice': 'S.slice(1)',
  'concat flat': "(S + 'abc').charCodeAt(1)",
  'toUpperCase': 'S.toUpperCase()',
  'split': "S.split('x', 10000)",
  'replace': "S.replace('q', '')",
  'trim': 'S.trim()',
  'normalize': 'S.normalize()',
  'isWellFormed': 'Z.isWellFormed()',
  'key': '({})[S + "a"]',
  'Number': 'Number(S)',
  'JSON.stringify': 'JSON.stringify(D)',
  'JSON.stringify string': 'JSON.stringify(S)',
  'JSON.parse': 'JSON.parse(J)',
  'array slice': 'D.slice()',
  'array concat': 'D.concat(D)',
  'array includes': 'D.includes(5)',
  'array indexOf': 'D.indexOf(5)',
  'array lastIndexOf': 'D.lastIndexOf(5)',
  'array reverse': 'D.reverse()',
  'array toReversed': 'D.toReversed()',
  'array with': 'D.with(1, 1)',
  'array fill': 'D.fill(1)',
  'array shift': 'D.unshift(D.shift())',
  'array splice': 'D.splice(1, 1, 1)',
  'array toSpliced': 'D.toSpliced(1, 1)',
  'array join': "D.join('')",
  'array sort': 'D.sort()',
  'array spread': '[...D]',
  'array apply': 'Math.max.apply(null, D.slice(0, 60000))',
  'array copyWithin': 'D.copyWithin(0, 1)',
  'array new': 'new Array(100000).fill(0)',
  'typed new': 'new Uint8Array(${8 * _m})',
  'typed fill': 'U.fill(1)',
  'typed slice': 'U.slice()',
  'typed set': 'U.set(U)',
  'typed copyWithin': 'U.copyWithin(0, 1)',
  'typed indexOf': 'U.indexOf(300)',
  'typed includes': 'U.includes(77)',
  'typed lastIndexOf': 'U.lastIndexOf(300)',
  'typed includes f64': 'T.includes(5)',
  'typed reverse': 'U.reverse()',
  'typed toReversed': 'U.toReversed()',
  'typed sort': 'T.sort()',
  'typed convert': 'new Float32Array(T)',
  'buffer slice': 'U.buffer.slice(1)',
  'Object.keys': 'Object.keys(O)',
  'object spread': '({...O})',
  'Object.keys array': 'Object.keys(D)',
  'Set clone': 'new Set(M)',
  'Set union': 'M.union && M.union(M)',
  'Set subset': 'M.isSubsetOf && M.isSubsetOf(M)',
  'BigInt mul': 'B * B',
  'BigInt add': 'B + B',
  'BigInt toString': 'B.toString()',
  'BigInt compare': 'B === B + 0n',
  'RegExp exec': '/q/.test(S)',
  'RegExp sticky': '/q/y.test(S)',
  'Date.parse': 'Date.parse(S)',
  'eval': "(0, eval)('1;'.repeat(20000))",
  'encodeURIComponent': 'encodeURIComponent(S)',
  'join strings': "W.join('')",
};
