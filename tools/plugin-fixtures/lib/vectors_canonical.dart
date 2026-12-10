/// The `canonical.json` vector file (task REF-108 of add-reference-plugins):
/// RFC 8785 (JCS) canonical bytes of strictly read JSON, shared by the Dart
/// host and the plugin SDK, whose signatures cover exactly these bytes.
///
/// Two sections:
///
/// * `cases`: inputs written by hand with their canonical form and verdict
///   written by hand next to them, taken from RFC 8785 (sections 3.2.2,
///   3.2.3, 3.2.4 and the number table of appendix B) and from the strict
///   reader's rules. [canonicalVectors] runs every case through the host's
///   `decodeStrictJson` and `canonicalJson` and throws when the host
///   disagrees, so a committed file is both hand-written and host-checked.
/// * `manifestCases`: for every case of `manifest.json`, the verdict of the
///   strict reader and, when it reads, the SHA-256 of the canonical bytes the
///   host signs. These are computed by the host (the reference
///   implementation of the signed bytes) so the SDK can prove byte equality
///   on the whole manifest corpus without the file growing by its size.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';

import 'vectors_manifest.dart';
import 'vectors_support.dart';

/// Limits the cases assume (names as in the SDK's `policy/limits.json`).
const canonicalLimits = <String, int>{
  'maxManifestBytes': maxManifestBytes,
  'maxManifestDepth': maxManifestDepth,
  'maxSafeInteger': maxSafeInteger,
};

class _Case {
  const _Case.ok(this.name, this.description, this.input, String this.canonical)
    : code = null,
      field = null;

  const _Case.bad(
    this.name,
    this.description,
    this.input,
    String this.code, [
    this.field,
  ]) : canonical = null;

  final String name;
  final String description;
  final Content input;
  final String? canonical;
  final String? code;
  final String? field;
}

const _malformed = 'manifest.malformed';
const _encoding = 'manifest.invalid-encoding';
const _duplicate = 'manifest.duplicate-key';

_Case _number(String name, String literal, String canonical) => _Case.ok(
  'number-$name',
  'RFC 8785 3.2.2.3 / appendix B: $literal serialises as $canonical '
      '(ECMAScript Number.prototype.toString).',
  Content.text('[$literal]'),
  '[$canonical]',
);

_Case _badNumber(String name, String literal, String why) => _Case.bad(
  'number-$name',
  'Strict reader: $literal is refused ($why).',
  Content.text('[$literal]'),
  _malformed,
);

String _nestedArrays(int depth) => '${'[' * depth}${']' * depth}';

String _nestedObjects(int depth) {
  var v = '{}';
  for (var i = 1; i < depth; i++) {
    v = '{"a":$v}';
  }
  return v;
}

/// The JSON text of the escape for the UTF-16 code unit [hex] (backslash, u,
/// four hex digits). Built at run time so the source stays plain ASCII.
String _e(String hex) => '\\u$hex';

/// The JSON text of the escaped surrogate pair for U+1F600.
final _grin = '${_e('d83d')}${_e('de00')}';

final List<_Case> _cases = [
  // RFC 8785 examples.
  _Case.ok(
    'rfc8785-3.2.2-example',
    'RFC 8785 section 3.2.2: the sample with numbers, string escapes and '
        'literals, and its published canonical form.',
    Content.text(
      '{\n'
      '  "numbers": [333333333.33333329, 1E30, 4.50, 2e-3, '
      '0.000000000000000000000000001],\n'
      '  "string": "${_e('20ac')}\$${_e('000F')}${_e('000a')}A\''
      '${_e('0042')}${_e('0022')}${_e('005c')}\\\\\\"\\/",\n'
      '  "literals": [null, true, false]\n'
      '}',
    ),
    '{"literals":[null,true,false],'
        '"numbers":[333333333.3333333,1e+30,4.5,0.002,1e-27],'
        '"string":"\u{20ac}\$${_e('000f')}\\nA\'B\\"\\\\\\\\\\"/"}',
  ),
  _Case.ok(
    'rfc8785-3.2.3-sorting',
    'RFC 8785 section 3.2.3: members sorted by UTF-16 code units, so the '
        'emoji (D83D DE00) sorts before U+FB33 although its code point is '
        'larger.',
    Content.text(
      '{\n'
      '  "${_e('20ac')}": "Euro Sign",\n'
      '  "\\r": "Carriage Return",\n'
      '  "${_e('fb33')}": "Hebrew Letter Dalet With Dagesh",\n'
      '  "1": "One",\n'
      '  "$_grin": "Emoji: Grinning Face",\n'
      '  "${_e('0080')}": "Control",\n'
      '  "${_e('00f6')}": "Latin Small Letter O With Diaeresis"\n'
      '}',
    ),
    '{"\\r":"Carriage Return","1":"One","\u{80}":"Control",'
        '"\u{f6}":"Latin Small Letter O With Diaeresis",'
        '"\u{20ac}":"Euro Sign","\u{1F600}":"Emoji: Grinning Face",'
        '"\u{fb33}":"Hebrew Letter Dalet With Dagesh"}',
  ),
  _Case.ok(
    'rfc8785-3.2.4-no-normalisation',
    'RFC 8785 section 3.2.4: strings are not Unicode-normalised (A followed '
        'by a combining ring stays two code points).',
    Content.text('{"Unnormalized Unicode":"A${_e('030a')}"}'),
    '{"Unnormalized Unicode":"A\u{30a}"}',
  ),

  // Numbers: RFC 8785 appendix B and the strict reader's range rules.
  _number('zero', '0', '0'),
  _number('minus-zero-integer', '-0', '0'),
  _number('minus-zero-fraction', '-0.0', '0'),
  _number('min-subnormal', '5e-324', '5e-324'),
  _number('minus-min-subnormal', '-5e-324', '-5e-324'),
  _number('max-double', '1.7976931348623157e308', '1.7976931348623157e+308'),
  _number(
    'minus-max-double',
    '-1.7976931348623157e308',
    '-1.7976931348623157e+308',
  ),
  _number('2-pow-53-as-fraction', '9007199254740992.0', '9007199254740992'),
  _number(
    'minus-2-pow-53-as-fraction',
    '-9007199254740992.0',
    '-9007199254740992',
  ),
  _number(
    'appendix-b-295147905179352830000',
    '2.9514790517935283e20',
    '295147905179352830000',
  ),
  _number(
    'appendix-b-9.999999999999997e22',
    '9.999999999999997e22',
    '9.999999999999997e+22',
  ),
  _number('appendix-b-1e23', '1e23', '1e+23'),
  _number(
    'appendix-b-1.0000000000000001e23',
    '1.0000000000000001e23',
    '1.0000000000000001e+23',
  ),
  _number(
    'appendix-b-999999999999999700000',
    '999999999999999700000.0',
    '999999999999999700000',
  ),
  _number(
    'appendix-b-999999999999999900000',
    '999999999999999900000.0',
    '999999999999999900000',
  ),
  _number('appendix-b-1e21', '1e21', '1e+21'),
  _number('1e20-largest-plain', '1e20', '100000000000000000000'),
  _number(
    'appendix-b-9.999999999999997e-7',
    '9.999999999999997e-7',
    '9.999999999999997e-7',
  ),
  _number('appendix-b-0.000001', '0.000001', '0.000001'),
  _number('1e-7-first-exponential', '1e-7', '1e-7'),
  _number(
    'appendix-b-333333333.3333332',
    '333333333.3333332',
    '333333333.3333332',
  ),
  _number(
    'appendix-b-333333333.33333325',
    '333333333.33333325',
    '333333333.33333325',
  ),
  _number(
    'appendix-b-333333333.3333333',
    '333333333.3333333',
    '333333333.3333333',
  ),
  _number(
    'appendix-b-333333333.3333334',
    '333333333.3333334',
    '333333333.3333334',
  ),
  _number(
    'appendix-b-333333333.33333343',
    '333333333.33333343',
    '333333333.33333343',
  ),
  _number(
    'appendix-b-minus-0.0000033333333333333333',
    '-0.0000033333333333333333',
    '-0.0000033333333333333333',
  ),
  _number(
    'appendix-b-1424953923781206.2',
    '1424953923781206.2',
    '1424953923781206.2',
  ),
  _number('underflow-to-zero', '1e-400', '0'),
  _number('exponent-giving-integer', '100e-2', '1'),
  _number('capital-exponent-plus', '1E+2', '100'),
  _number('trailing-fraction-zero', '4.50', '4.5'),
  _number('small-exponent', '123e-20', '1.23e-18'),
  _number('one-tenth', '0.1', '0.1'),
  _number('max-safe-integer', '9007199254740991', '9007199254740991'),
  _number('minus-max-safe-integer', '-9007199254740991', '-9007199254740991'),
  _badNumber(
    '2-pow-53-integer',
    '9007199254740992',
    'an integer literal beyond 2^53-1; RFC 8785 itself would accept it',
  ),
  _badNumber('17-digit-integer', '12345678901234567', 'beyond 2^53-1'),
  _badNumber('overflow', '1e400', 'not finite'),
  _badNumber('nan', 'NaN', 'not JSON'),
  _badNumber('infinity', '-Infinity', 'not JSON'),
  _badNumber('leading-zero', '01', 'leading zero'),

  // Strings.
  _Case.ok(
    'string-control-characters',
    'RFC 8785 3.2.2.2: the five short escapes, other controls as lowercase '
        'six-character escapes, DEL (U+007F) literal.',
    Content.text(
      '["${_e('0000')}${_e('0001')}${_e('001F')}${_e('007f')}'
      '\\b\\t\\n\\f\\r${_e('000b')}"]',
    ),
    '["${_e('0000')}${_e('0001')}${_e('001f')}\u{7f}'
        '\\b\\t\\n\\f\\r${_e('000b')}"]',
  ),
  _Case.ok(
    'string-solidus-and-quotes',
    'An escaped solidus becomes "/"; quote and backslash keep their short '
        'escapes, also when they were written as six-character escapes.',
    Content.text(
      r'["\/", "\"", "\\", "'
      '${_e('005C')}${_e('0022')}"]',
    ),
    r'["/","\"","\\","\\\""]',
  ),
  _Case.ok(
    'string-non-ascii-literal',
    'Non-ASCII is written literally in UTF-8, including U+2028, U+2029, '
        'U+FEFF and uppercase hex escapes of letters.',
    Content.text(
      '["${_e('00E9')}", "\u{e9}", "${_e('2028')}${_e('2029')}", '
      '"${_e('FEFF')}"]',
    ),
    '["\u{e9}","\u{e9}","\u{2028}\u{2029}","\u{feff}"]',
  ),
  _Case.ok(
    'string-astral-pair',
    'A surrogate pair escape becomes the 4-byte UTF-8 character.',
    Content.text('["$_grin", "\u{1F600}"]'),
    '["\u{1F600}","\u{1F600}"]',
  ),
  _Case.bad(
    'string-lone-high-surrogate',
    'A lone high surrogate escape has no UTF-8 form (RFC 8785 3.2.2.2).',
    Content.text('["${_e('d800')}"]'),
    _encoding,
  ),
  _Case.bad(
    'string-lone-low-surrogate',
    'A lone low surrogate escape.',
    Content.text('["a${_e('dc00')}b"]'),
    _encoding,
  ),
  _Case.bad(
    'string-surrogates-reversed',
    'Low then high surrogate is two lone surrogates.',
    Content.text('["${_e('de00')}${_e('d83d')}"]'),
    _encoding,
  ),
  _Case.bad(
    'key-lone-surrogate',
    'A lone surrogate in a member name.',
    Content.text('{"${_e('d800')}":1}'),
    _encoding,
  ),
  const _Case.bad(
    'string-raw-control',
    'A raw control character in a string is not JSON.',
    Content.text('["a\u{1}b"]'),
    _malformed,
  ),

  // Member order.
  _Case.ok(
    'order-astral-vs-private-use',
    'UTF-16 order puts U+1F600 (D83D...) before U+E000 and U+FB33; code '
        'point order would not.',
    Content.text('{"${_e('fb33')}":1,"$_grin":2,"${_e('e000')}":3,"a":4,"":5}'),
    '{"":5,"a":4,"\u{1F600}":2,"\u{e000}":3,"\u{fb33}":1}',
  ),
  const _Case.ok(
    'order-prefixes',
    'A key sorts before every longer key it is a prefix of.',
    Content.text('{"ab":1,"b":2,"a":3,"aa":4}'),
    '{"a":3,"aa":4,"ab":1,"b":2}',
  ),
  const _Case.ok(
    'order-integer-like-and-proto',
    'Integer-like names sort as strings (ECMAScript objects would list them '
        'first, numerically); "__proto__" is an ordinary member.',
    Content.text('{"10":1,"9":2,"__proto__":{"x":1},"1":3,"constructor":4}'),
    '{"1":3,"10":1,"9":2,"__proto__":{"x":1},"constructor":4}',
  ),
  const _Case.ok(
    'order-case',
    'Uppercase letters sort before lowercase (code units, not locale).',
    Content.text('{"b":1,"B":2,"a":3,"A":4}'),
    '{"A":4,"B":2,"a":3,"b":1}',
  ),
  const _Case.ok(
    'order-nested',
    'Members of nested objects are sorted too; array order is kept.',
    Content.text('{"z":[{"b":1,"a":2},3],"y":{"d":null,"c":true}}'),
    '{"y":{"c":true,"d":null},"z":[{"a":2,"b":1},3]}',
  ),

  // Duplicate keys.
  const _Case.bad(
    'duplicate-key',
    'A repeated member name.',
    Content.text('{"a":1,"a":2}'),
    _duplicate,
    'a',
  ),
  _Case.bad(
    'duplicate-key-escaped',
    'Names are compared after unescaping: "a" and its six-character escape '
        'collide.',
    Content.text('{"a":1,"${_e('0061')}":2}'),
    _duplicate,
    'a',
  ),
  const _Case.bad(
    'duplicate-key-nested-in-array',
    'A repeated name deep inside an array element.',
    Content.text('{"x":[{"b":1,"b":2}]}'),
    _duplicate,
    'x[0].b',
  ),
  _Case.bad(
    'duplicate-key-astral',
    'The same astral name written as a pair escape and literally.',
    Content.text('{"$_grin":1,"\u{1F600}":2}'),
    _duplicate,
    '\u{1F600}',
  ),

  // Structure and whitespace.
  const _Case.ok(
    'whitespace-removed',
    'Insignificant whitespace (space, tab, CR, LF) is dropped.',
    Content.text(' \t\r\n{ "a" : [ 1 , 2 ] ,\n "b" : { } } \n'),
    '{"a":[1,2],"b":{}}',
  ),
  const _Case.ok('empty-object', 'An empty object.', Content.text('{}'), '{}'),
  const _Case.ok('empty-array', 'An empty array.', Content.text('[]'), '[]'),
  const _Case.ok(
    'scalars',
    'Scalars and literals inside an array.',
    Content.text('[null, true, false, "", 0, -1.5]'),
    '[null,true,false,"",0,-1.5]',
  ),
  const _Case.ok(
    'top-level-string',
    'A top-level scalar is canonicalised like any value.',
    Content.text(' "x" '),
    '"x"',
  ),
  _Case.ok(
    'depth-32-arrays',
    'Nesting of exactly 32 arrays is the limit and reads.',
    Content.text(_nestedArrays(32)),
    _nestedArrays(32),
  ),
  _Case.bad(
    'depth-33-arrays',
    'Nesting of 33 arrays is over the limit.',
    Content.text(_nestedArrays(33)),
    _malformed,
  ),
  _Case.ok(
    'depth-32-objects',
    'Nesting of exactly 32 objects is the limit and reads.',
    Content.text(_nestedObjects(32)),
    _nestedObjects(32),
  ),
  _Case.bad(
    'depth-33-objects',
    'Nesting of 33 objects is over the limit.',
    Content.text(_nestedObjects(33)),
    _malformed,
  ),
  const _Case.ok(
    'size-at-limit',
    'Exactly 262144 bytes (padding is trailing whitespace) reads.',
    Content.text('{}', padTo: maxManifestBytes),
    '{}',
  ),
  const _Case.bad(
    'size-over-limit',
    'One byte over 262144 is too large.',
    Content.text('{}', padTo: maxManifestBytes + 1),
    'package.too-large',
    'manifest.json',
  ),
  const _Case.bad(
    'trailing-comma',
    'A trailing comma is not JSON.',
    Content.text('[1,]'),
    _malformed,
  ),
  const _Case.bad(
    'trailing-data',
    'Data after the value.',
    Content.text('{} {}'),
    _malformed,
  ),
  const _Case.bad(
    'empty-input',
    'No value at all.',
    Content.text(''),
    _malformed,
  ),

  // Encoding.
  _Case.bad(
    'utf8-bom',
    'A leading byte order mark is refused.',
    Content.bytes([0xEF, 0xBB, 0xBF, ...utf8.encode('{}')]),
    _encoding,
  ),
  _Case.bad(
    'utf8-invalid-byte',
    'The byte 0xFF is never UTF-8.',
    Content.bytes([0x5B, 0x22, 0xFF, 0x22, 0x5D]),
    _encoding,
  ),
  _Case.bad(
    'utf8-overlong',
    'An overlong encoding of "/" (C0 AF).',
    Content.bytes([0x5B, 0x22, 0xC0, 0xAF, 0x22, 0x5D]),
    _encoding,
  ),
  _Case.bad(
    'utf8-encoded-surrogate',
    'A UTF-16 surrogate encoded as UTF-8 (ED A0 80).',
    Content.bytes([0x5B, 0x22, 0xED, 0xA0, 0x80, 0x22, 0x5D]),
    _encoding,
  ),
];

Uint8List _bytesOf(Map<String, Object?> content) {
  final List<int> base;
  if (content['text'] case final String text) {
    base = utf8.encode(text);
  } else if (content['base64'] case final String b64) {
    base = base64.decode(b64);
  } else {
    base = utf8.encode(jsonEncode(content['json']));
  }
  final padTo = content['padTo'] as int?;
  if (padTo == null) return Uint8List.fromList(base);
  return Uint8List.fromList([
    ...base,
    ...List<int>.filled(
      padTo - base.length,
      (content['padByte'] as int?) ?? 0x20,
    ),
  ]);
}

String _sha256Hex(List<int> bytes) => [
  for (final b in const DartSha256().hashSync(bytes).bytes)
    b.toRadixString(16).padLeft(2, '0'),
].join();

/// What the host makes of [bytes]: the canonical text, or the strict-read
/// error.
({String? canonical, String? code, String? field}) _host(List<int> bytes) {
  try {
    final text = canonicalJsonString(decodeStrictJson(bytes));
    return (canonical: text, code: null, field: null);
  } on StrictJsonException catch (e) {
    return (canonical: null, code: e.error.code.code, field: e.error.field);
  }
}

Map<String, Object?> _expected(
  String? canonical,
  String? code,
  String? field,
) => canonical != null
    ? {
        'ok': true,
        'canonical': canonical,
        'sha256': _sha256Hex(utf8.encode(canonical)),
      }
    : {'ok': false, 'code': code, 'field': ?field};

/// The whole `canonical.json` vector file. Throws [StateError] when the host
/// disagrees with a hand-written expectation.
Map<String, Object?> canonicalVectors() {
  final cases = <Map<String, Object?>>[];
  for (final c in _cases) {
    final input = c.input.toJson();
    final got = _host(_bytesOf(input));
    if (got.canonical != c.canonical ||
        got.code != c.code ||
        got.field != c.field) {
      throw StateError(
        'canonical vector ${c.name}: the host gives '
        '${got.canonical ?? '${got.code} ${got.field}'}, the case expects '
        '${c.canonical ?? '${c.code} ${c.field}'}',
      );
    }
    cases.add({
      'name': c.name,
      'description': c.description,
      'input': input,
      'expected': _expected(c.canonical, c.code, c.field),
    });
  }

  final manifestCases = <Map<String, Object?>>[];
  for (final m
      in (manifestVectors()['cases']! as List<Object?>)
          .cast<Map<String, Object?>>()) {
    final name = m['name']! as String;
    final bytes = m['inputEncoding'] == 'bytes'
        ? _bytesOf((m['input']! as Map).cast<String, Object?>())
        : _bytesOf({'json': m['input']});
    final got = _host(bytes);
    final expected = _expected(got.canonical, got.code, got.field)
      ..remove('canonical');
    manifestCases.add({
      'name': name,
      'description':
          'Canonical form (SHA-256) or strict-read verdict of manifest.json '
          'case $name, as the host computes it.',
      'expected': expected,
    });
  }

  return {
    'format': vectorFormat,
    'note':
        'Generated by tools/plugin-fixtures (make plugin-fixtures); do not '
        'edit by hand. Schema: vectors/README.md.',
    'limits': canonicalLimits,
    'cases': cases,
    'manifestCases': manifestCases,
  };
}
