import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

/// The double whose IEEE-754 bit pattern is [hex] (16 hex digits).
double fromBits(String hex) {
  final data = ByteData(8)
    ..setUint32(0, int.parse(hex.substring(0, 8), radix: 16))
    ..setUint32(4, int.parse(hex.substring(8), radix: 16));
  return data.getFloat64(0);
}

String canon(Object? value) => utf8.decode(canonicalJson(value));

Object? parse(String text) => decodeStrictJson(utf8.encode(text));

void main() {
  group('RFC 8785 Appendix B number serialisation', () {
    // IEEE-754 bit pattern -> expected ECMAScript string. Each expected value
    // was re-checked with Node (DataView.setBigUint64 + JSON.stringify).
    const vectors = {
      '0000000000000000': '0',
      '8000000000000000': '0', // minus zero
      '0000000000000001': '5e-324', // smallest subnormal
      '8000000000000001': '-5e-324',
      '7fefffffffffffff': '1.7976931348623157e+308', // largest double
      'ffefffffffffffff': '-1.7976931348623157e+308',
      '4340000000000000': '9007199254740992', // 2^53
      'c340000000000000': '-9007199254740992',
      '4430000000000000': '295147905179352830000', // 2^68
      '44b52d02c7e14af5': '9.999999999999997e+22',
      '44b52d02c7e14af6': '1e+23',
      '44b52d02c7e14af7': '1.0000000000000001e+23',
      '444b1ae4d6e2ef4e': '999999999999999700000',
      '444b1ae4d6e2ef4f': '999999999999999900000',
      '444b1ae4d6e2ef50': '1e+21', // the 1e21 boundary
      '3eb0c6f7a0b5ed8c': '9.999999999999997e-7',
      '3eb0c6f7a0b5ed8d': '0.000001', // the 1e-6 boundary
      '41b3de4355555553': '333333333.3333332',
      '41b3de4355555554': '333333333.33333325',
      '41b3de4355555555': '333333333.3333333',
      '41b3de4355555556': '333333333.3333334',
      '41b3de4355555557': '333333333.33333343',
      'becbf647612f3696': '-0.0000033333333333333333',
      '43143ff3c1cb0959': '1424953923781206.2',
    };
    for (final MapEntry(key: bits, value: expected) in vectors.entries) {
      test('$bits -> $expected', () {
        final x = fromBits(bits);
        expect(formatEcmaScriptNumber(x), expected);
        expect(canon(x), expected);
      });
    }

    test('NaN and Infinity are errors', () {
      for (final bits in ['7fffffffffffffff', '7ff0000000000000']) {
        final x = fromBits(bits);
        expect(() => canonicalJson(x), throwsA(isA<CanonicalJsonException>()));
        expect(
          () => formatEcmaScriptNumber(x),
          throwsA(isA<CanonicalJsonException>()),
        );
      }
      expect(
        () => canonicalJson(double.negativeInfinity),
        throwsA(isA<CanonicalJsonException>()),
      );
    });
  });

  group('Node cross-check table', () {
    // Expected strings generated with Node: JSON.stringify(x) for each x.
    const table = <(double, String)>[
      (0.1, '0.1'),
      (0.2, '0.2'),
      (0.30000000000000004, '0.30000000000000004'),
      (0.3333333333333333, '0.3333333333333333'),
      (0.6666666666666666, '0.6666666666666666'),
      (100, '100'),
      (1e21, '1e+21'),
      (1e20, '100000000000000000000'),
      (1.2345678901234568e20, '123456789012345680000'),
      (1e-6, '0.000001'),
      (1e-7, '1e-7'),
      (1.5e-7, '1.5e-7'),
      (0.000001234, '0.000001234'),
      (-0.000001, '-0.000001'),
      (1e300, '1e+300'),
      (-1e-300, '-1e-300'),
      (2.2250738585072014e-308, '2.2250738585072014e-308'),
      (2.225073858507201e-308, '2.225073858507201e-308'),
      (4.9e-324, '5e-324'),
      (1e22, '1e+22'),
      (1e23, '1e+23'),
      (5e-7, '5e-7'),
      (123.456, '123.456'),
      (-123.456, '-123.456'),
      (0.5, '0.5'),
      (-0.5, '-0.5'),
      (3.14159, '3.14159'),
      (9007199254740994, '9007199254740994'),
      (1152921504606846976, '1152921504606847000'),
      (1180591620717411303424, '1.1805916207174113e+21'),
      (123456789000000, '123456789000000'),
      (1.2345678901234567, '1.2345678901234567'),
      (10000000000000000, '10000000000000000'),
      (11000000000000000, '11000000000000000'),
      (4.35, '4.35'),
      (0.001, '0.001'),
      (0.0001, '0.0001'),
      (123e-20, '1.23e-18'),
      (9.999999999999999e20, '999999999999999900000'),
      (7e-6, '0.000007'),
      (7e-7, '7e-7'),
      (-1e21, '-1e+21'),
      (25e20, '2.5e+21'),
      (1.0000000000000002, '1.0000000000000002'),
      (-1.5, '-1.5'),
      (1e-5, '0.00001'),
    ];
    test('has at least 40 entries', () {
      expect(table.length, greaterThanOrEqualTo(40));
    });
    for (final (x, expected) in table) {
      test(
        '$x -> $expected',
        () => expect(formatEcmaScriptNumber(x), expected),
      );
    }

    test(
      'Dart double.toString differs where ECMAScript formatting is used',
      () {
        // These are the cases a naive `toString()` would get wrong.
        expect(100.0.toString(), isNot('100'));
        expect(formatEcmaScriptNumber(100), '100');
        expect((-0.0).toString(), isNot('0'));
        expect(formatEcmaScriptNumber(-0.0), '0');
        expect(formatEcmaScriptNumber(1e20), '100000000000000000000');
      },
    );
  });

  group('RFC 8785 section 3.2.2 sample', () {
    test('mixed structure, numbers and string escapes', () {
      const input = r'''
{
  "numbers": [333333333.33333329, 1E30, 4.50, 2e-3, 0.000000000000000000000000001],
  "string": "\u20ac$\u000F\u000aA'\u0042\u0022\u005c\\\"\/",
  "literals": [null, true, false]
}''';
      expect(
        canon(parse(input)),
        r'{"literals":[null,true,false],"numbers":[333333333.3333333,1e+30,'
        r'''4.5,0.002,1e-27],"string":"€$\u000f\nA'B\"\\\\\"/"}''',
      );
    });
  });

  group('RFC 8785 section 3.2.3 sorting', () {
    test('keys sorted by UTF-16 code units', () {
      const input = r'''
{
  "\u20ac": "Euro Sign",
  "\r": "Carriage Return",
  "\ufb33": "Hebrew Letter Dalet With Dagesh",
  "1": "One",
  "\ud83d\ude00": "Emoji: Grinning Face",
  "\u0080": "Control",
  "\u00f6": "Latin Small Letter O With Diaeresis"
}''';
      final bytes = canonicalJson(parse(input));
      // Bytes produced by the same sorted JSON.stringify in Node; the order
      // is \r, 1, U+0080, U+00F6, U+20AC, U+1F600 (D83D), U+FB33.
      const hex =
          '7b225c72223a2243617272696167652052657475726e222c2231223a224f6e65'
          '222c22c280223a22436f6e74726f6c222c22c3b6223a224c6174696e20536d61'
          '6c6c204c6574746572204f205769746820446961657265736973222c22e282ac'
          '223a224575726f205369676e222c22f09f9880223a22456d6f6a693a20477269'
          '6e6e696e672046616365222c22efacb3223a2248656272657720'
          '4c65747465722044616c6574205769746820446167657368227d';
      expect(bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(), hex);
    });

    test('code unit order differs from code point order', () {
      // U+1F600 is encoded as D83D DE00, which sorts before U+FB33 by code
      // unit but after it by code point.
      expect(compareUtf16('\u{1F600}', '\u{FB33}'), lessThan(0));
      expect(
        canon({'\u{FB33}': 1, '\u{1F600}': 2}),
        '{"\u{1F600}":2,"\u{FB33}":1}',
      );
    });
  });

  group('string escaping', () {
    test('short escapes, lowercase \\u00xx and literal everything else', () {
      expect(canon('"\\\b\t\n\f\r'), r'"\"\\\b\t\n\f\r"');
      expect(canon('\u0000\u001f\u000b'), r'"\u0000\u001f\u000b"');
      expect(
        canon('/\u007f\u{2028}\u{2029}\u{E9}'),
        '"/\u007f\u{2028}\u{2029}\u{E9}"',
      );
      expect(canon('\u{1F600}'), '"\u{1F600}"');
    });

    test('lone surrogates are rejected', () {
      for (final s in ['\uD800', '\uDC00', 'a\uD83Db', '\uDE00\uD83D']) {
        expect(() => canonicalJson(s), throwsA(isA<CanonicalJsonException>()));
        expect(
          () => canonicalJson({s: 1}),
          throwsA(isA<CanonicalJsonException>()),
        );
      }
    });
  });

  group('structure and rejection', () {
    test('no insignificant whitespace, nested values', () {
      expect(
        canon({
          'b': [1, 2.5, 'x', null, true, <Object?>[], <String, Object?>{}],
          'a': {'z': false, 'y': -0.0},
        }),
        '{"a":{"y":0,"z":false},"b":[1,2.5,"x",null,true,[],{}]}',
      );
    });

    test('integers within the safe range only', () {
      expect(canon(9007199254740991), '9007199254740991');
      expect(canon(-9007199254740991), '-9007199254740991');
      for (final n in [9007199254740992, -9007199254740992, 1 << 62]) {
        expect(() => canonicalJson(n), throwsA(isA<CanonicalJsonException>()));
      }
      expect(
        () => canonicalJson(-9223372036854775807 - 1),
        throwsA(isA<CanonicalJsonException>()),
      );
    });

    test('non-string keys and foreign objects are rejected', () {
      expect(
        () => canonicalJson({1: 'a'}),
        throwsA(isA<CanonicalJsonException>()),
      );
      expect(
        () => canonicalJson([DateTime(2026)]),
        throwsA(isA<CanonicalJsonException>()),
      );
      expect(
        () => canonicalJson({'a': double.nan}),
        throwsA(isA<CanonicalJsonException>()),
      );
    });

    test('output is UTF-8', () {
      expect(canonicalJson('\u{20AC}'), [0x22, 0xE2, 0x82, 0xAC, 0x22]);
    });
  });

  group('properties', () {
    final random = Random(8785);

    Object? randomValue(int depth) {
      switch (random.nextInt(depth > 3 ? 5 : 7)) {
        case 0:
          return null;
        case 1:
          return random.nextBool();
        case 2:
          return random.nextInt(1 << 31) - (1 << 30);
        case 3:
          final bits = ByteData(8)
            ..setUint32(0, random.nextInt(1 << 32))
            ..setUint32(4, random.nextInt(1 << 32));
          final d = bits.getFloat64(0);
          // The strict reader refuses integer literals beyond 2^53 - 1, which
          // is how ECMAScript prints integral doubles below 1e21; such values
          // never occur in a manifest, so they are left out of this property.
          final unreadable = d.abs() > 9007199254740991 && d.abs() < 1e21;
          return d.isFinite && !unreadable ? d : 0.5;
        case 4:
          return String.fromCharCodes([
            for (var i = 0; i < random.nextInt(6); i++)
              [0x0A, 0x22, 0x41, 0x7F, 0xE9, 0x20AC, 0x1F600][random.nextInt(
                7,
              )],
          ]);
        case 5:
          return [
            for (var i = 0; i < random.nextInt(4); i++) randomValue(depth + 1),
          ];
        default:
          return {
            for (var i = 0; i < random.nextInt(4); i++)
              String.fromCharCodes([
                0x61 + random.nextInt(3),
                [0x31, 0xF6, 0x1F600][random.nextInt(3)],
              ]): randomValue(
                depth + 1,
              ),
          };
      }
    }

    test('canonicalise(parse(canonicalise(x))) is stable', () {
      for (var i = 0; i < 500; i++) {
        final x = randomValue(0);
        final once = canonicalJson(x);
        final twice = canonicalJson(decodeStrictJson(once));
        expect(twice, once, reason: utf8.decode(once));
      }
    });

    test('key order permutations give identical bytes', () {
      final entries = {
        'id': 'x',
        'b': [1, 2],
        'a': {'q': 1, 'p': 2},
        '\u{20AC}': true,
        '\r': null,
      }.entries.toList();
      final expected = canonicalJson(Map.fromEntries(entries));
      for (var i = 0; i < 50; i++) {
        entries.shuffle(random);
        expect(canonicalJson(Map.fromEntries(entries)), expected);
      }
    });

    test('parsed numbers re-serialise to the shortest form', () {
      for (final (text, expected) in [
        ('1.0', '1'),
        ('1E2', '100'),
        ('-0', '0'),
        ('-0.0', '0'),
        ('0.10', '0.1'),
        ('1e-7', '1e-7'),
        ('12345678901234567890e2', '1.2345678901234568e+21'),
      ]) {
        expect(canon(parse(text)), expected, reason: text);
      }
    });
  });
}
