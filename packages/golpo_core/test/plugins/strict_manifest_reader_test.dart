import 'dart:convert';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import 'manifest_model_test.dart' show validJson;

/// A JSON `\uXXXX` escape, built so the source never spells one directly.
String esc(String hex) => '${r'\'}u$hex';

List<int> bytes(String text) => utf8.encode(text);

/// The code of the error [decodeStrictJson] throws for [input].
PackageErrorCode? failure(List<int> input, {int? maxDepth}) {
  try {
    decodeStrictJson(input, maxDepth: maxDepth ?? maxManifestDepth);
  } on StrictJsonException catch (e) {
    return e.error.code;
  }
  return null;
}

PackageErrorCode? textFailure(String text) => failure(bytes(text));

String nested(int depth) => '${'[' * depth}${']' * depth}';

void main() {
  group('UTF-8', () {
    test('accepts well-formed multi-byte text', () {
      expect(
        decodeStrictJson([
          0x22, 0xC3, 0xA9, 0xE2, 0x82, 0xAC, 0xF0, 0x9F, //
          0x98, 0x80, 0x22,
        ]),
        '\u{E9}\u{20AC}\u{1F600}',
      );
      expect(
        decodeStrictJson([0x22, 0xF4, 0x8F, 0xBF, 0xBF, 0x22]),
        '\u{10FFFF}',
      );
    });

    final invalid = <String, List<int>>{
      'byte order mark': [0xEF, 0xBB, 0xBF, 0x7B, 0x7D],
      'overlong two-byte "/"': [0x22, 0xC0, 0xAF, 0x22],
      'overlong two-byte NUL': [0x22, 0xC0, 0x80, 0x22],
      'overlong lead C1': [0x22, 0xC1, 0xBF, 0x22],
      'overlong three-byte': [0x22, 0xE0, 0x80, 0xAF, 0x22],
      'overlong four-byte': [0x22, 0xF0, 0x80, 0x80, 0xAF, 0x22],
      'encoded high surrogate': [0x22, 0xED, 0xA0, 0x80, 0x22],
      'encoded low surrogate': [0x22, 0xED, 0xBF, 0xBF, 0x22],
      'CESU-8 surrogate pair': [0x22, 0xED, 0xA0, 0xBD, 0xED, 0xB8, 0x80, 0x22],
      'above U+10FFFF': [0x22, 0xF4, 0x90, 0x80, 0x80, 0x22],
      'lead byte F5': [0x22, 0xF5, 0x80, 0x80, 0x80, 0x22],
      'lone continuation byte': [0x22, 0x80, 0x22],
      'truncated sequence': [0x22, 0xE2, 0x82],
      'truncated before quote': [0x22, 0xE2, 0x82, 0x22],
      'FF byte': [0x22, 0xFF, 0x22],
      'Latin-1 text': [0x22, 0xE9, 0x22],
      'not a byte': [0x22, 0x100, 0x22],
    };
    for (final MapEntry(key: name, value: input) in invalid.entries) {
      test('rejects $name', () {
        expect(failure(input), PackageErrorCode.manifestInvalidEncoding);
      });
    }

    test('rejects escaped lone surrogates', () {
      for (final s in [
        esc('d800'),
        esc('dc00'),
        '${esc('d83d')}x',
        '${esc('de00')}${esc('d83d')}',
        '${esc('d83d')}${esc('d83d')}',
      ]) {
        expect(textFailure('"$s"'), PackageErrorCode.manifestInvalidEncoding);
        expect(
          textFailure('{"$s":1}'),
          PackageErrorCode.manifestInvalidEncoding,
        );
      }
      expect(
        decodeStrictJson(bytes('"${esc('d83d')}${esc('de00')}"')),
        '\u{1F600}',
      );
    });
  });

  group('duplicate keys', () {
    test('at the top level', () {
      expect(
        textFailure('{"a":1,"a":2}'),
        PackageErrorCode.manifestDuplicateKey,
      );
      expect(
        textFailure('{"a":1,"a":1}'),
        PackageErrorCode.manifestDuplicateKey,
      );
    });

    test('nested in objects and arrays', () {
      expect(
        textFailure('{"x":{"y":[{"k":1,"j":2,"k":3}]}}'),
        PackageErrorCode.manifestDuplicateKey,
      );
    });

    test('compared after unescaping', () {
      expect(
        textFailure('{"a":1,"${esc('0061')}":2}'),
        PackageErrorCode.manifestDuplicateKey,
      );
      expect(
        textFailure('{"${r'\/'}":1,"/":2}'),
        PackageErrorCode.manifestDuplicateKey,
      );
      expect(
        failure([
          ...bytes('{"'),
          0xC3, 0xA9, //
          ...bytes('":1,"${esc('00e9')}":2}'),
        ]),
        PackageErrorCode.manifestDuplicateKey,
      );
    });

    test('names the duplicated field', () {
      final result = readManifestBytes(
        bytes('{"bundle":{"file":"a.js","file":"b.js"}}'),
      );
      expect(result.errors.single.code, PackageErrorCode.manifestDuplicateKey);
      expect(result.errors.single.field, 'bundle.file');
    });

    test('equal keys in different objects are fine', () {
      expect(decodeStrictJson(bytes('{"a":{"a":1},"b":[{"a":2},{"a":3}]}')), {
        'a': {'a': 1},
        'b': [
          {'a': 2},
          {'a': 3},
        ],
      });
    });
  });

  group('non-JSON extras', () {
    for (final text in [
      '',
      ' ',
      '{}x',
      '{} {}',
      '{"a":1,}',
      '[1,]',
      '[,1]',
      '{"a":1 "b":2}',
      '{"a" 1}',
      '{a:1}',
      "{'a':1}",
      '{"a":1}//c',
      '/*c*/{}',
      '{"a":NaN}',
      '{"a":Infinity}',
      '{"a":-Infinity}',
      '[01]',
      '[-]',
      '[+1]',
      '[1.]',
      '[.5]',
      '[1e]',
      '[0x10]',
      '[True]',
      '[nul]',
      '["tab\tin string"]',
      '["new\nline"]',
      '["${r'\x41'}"]',
      '["${esc('12')}"]',
      '["unterminated',
      '{"a":1',
      '\u000b{}',
      ' {}',
      '[1e400]',
      '[-1e400]',
      '[9007199254740992]',
      '[-9007199254740992]',
      '[123456789012345678901234567890]',
    ]) {
      test('rejects ${jsonEncode(text)}', () {
        expect(textFailure(text), PackageErrorCode.manifestMalformed);
      });
    }

    test('accepts RFC 8259 whitespace and every escape', () {
      expect(
        decodeStrictJson(
          bytes(
            ' \t\r\n{"s":"${r'\"\\\/\b\f\n\r\t'}${esc('0041')}${esc('00E9')}"'
            ',"n":[0,-0,1.5e+3,2E-2,-9007199254740991],"l":[true,false,null]}'
            ' \n',
          ),
        ),
        {
          's': '"\\/\b\f\n\r\tA\u{E9}',
          'n': [0, 0, 1500.0, 0.02, -9007199254740991],
          'l': [true, false, null],
        },
      );
    });

    test('integers stay ints, fractions and exponents become doubles', () {
      expect(decodeStrictJson(bytes('[10, 10.0, 1e1]')), [
        isA<int>(),
        isA<double>(),
        isA<double>(),
      ]);
    });

    test('accepts any top-level value', () {
      expect(decodeStrictJson(bytes('"x"')), 'x');
      expect(decodeStrictJson(bytes(' 7 ')), 7);
    });
  });

  group('limits', () {
    test('nesting up to the limit is accepted', () {
      expect(failure(bytes(nested(maxManifestDepth))), isNull);
      expect(failure(bytes(nested(3)), maxDepth: 3), isNull);
    });

    test('nesting beyond the limit is rejected', () {
      expect(
        failure(bytes(nested(maxManifestDepth + 1))),
        PackageErrorCode.manifestMalformed,
      );
      expect(
        failure(bytes('{"a":{"b":[1]}}'), maxDepth: 2),
        PackageErrorCode.manifestMalformed,
      );
      // Far deeper than any stack would tolerate without the limit.
      expect(
        failure(bytes(nested(100000))),
        PackageErrorCode.manifestMalformed,
      );
    });

    test('size up to 256 KB is accepted, beyond it rejected', () {
      expect(maxManifestBytes, 256 * 1024);
      String padded(int size) => '"${'a' * (size - 2)}"';
      expect(failure(bytes(padded(maxManifestBytes))), isNull);
      expect(
        failure(bytes(padded(maxManifestBytes + 1))),
        PackageErrorCode.packageTooLarge,
      );
      final result = readManifestBytes(List.filled(maxManifestBytes + 1, 0x20));
      expect(result.errors.single.code, PackageErrorCode.packageTooLarge);
    });
  });

  group('readManifestBytes', () {
    test('parses a valid manifest', () {
      final result = readManifestBytes(bytes(jsonEncode(validJson())));
      expect(result.errors, isEmpty);
      expect(result.manifest!.id, 'org.librivox.catalog');
    });

    test('rejects a non-object top level', () {
      for (final text in ['[]', '"x"', 'null']) {
        final result = readManifestBytes(bytes(text));
        expect(result.errors.single.code, PackageErrorCode.manifestMalformed);
      }
    });

    test('reports encoding and duplicate errors as package errors', () {
      expect(
        readManifestBytes([0xEF, 0xBB, 0xBF, 0x7B, 0x7D]).errors.single.code,
        PackageErrorCode.manifestInvalidEncoding,
      );
      expect(
        readManifestBytes(bytes('{"id":"a","id":"b"}')).errors.single.code,
        PackageErrorCode.manifestDuplicateKey,
      );
    });

    test('runs structural checks after the strict read', () {
      final json = validJson()..remove('name');
      final result = readManifestBytes(bytes(jsonEncode(json)));
      expect(result.errors.single.code, PackageErrorCode.manifestMissingField);
    });

    test('runs validators', () {
      final result = readManifestBytes(
        bytes(jsonEncode(validJson())),
        validators: [_RejectAll()],
      );
      expect(result.errors.single.code, PackageErrorCode.manifestInvalidField);
    });
  });

  group('canonical round trip', () {
    test('whitespace and key order do not change the canonical bytes', () {
      final json = validJson();
      final compact = utf8.encode(jsonEncode(json));
      final pretty = utf8.encode(
        const JsonEncoder.withIndent('\t').convert(json),
      );
      final reversed = utf8.encode(jsonEncode(_reverseKeys(json)));
      final expected = canonicalJson(decodeStrictJson(compact));
      expect(canonicalJson(decodeStrictJson(pretty)), expected);
      expect(canonicalJson(decodeStrictJson(reversed)), expected);
      expect(readManifestBytes(reversed).errors, isEmpty);
      // Canonical bytes are themselves strict JSON that reads back to the
      // same canonical bytes.
      expect(canonicalJson(decodeStrictJson(expected)), expected);
      expect(
        utf8.decode(expected),
        startsWith('{"apiVersion":"1.0","author":'),
      );
    });

    test('escape spelling does not change the canonical bytes', () {
      final plain = decodeStrictJson(bytes('{"k":"/A"}'));
      final escaped = decodeStrictJson(bytes('{"k":"${r'\/'}${esc('0041')}"}'));
      expect(canonicalJson(escaped), canonicalJson(plain));
    });
  });
}

Object? _reverseKeys(Object? value) => switch (value) {
  Map<String, Object?>() => {
    for (final key in value.keys.toList().reversed)
      key: _reverseKeys(value[key]),
  },
  List<Object?>() => [for (final v in value) _reverseKeys(v)],
  _ => value,
};

class _RejectAll implements ManifestValidator {
  @override
  List<PackageError> validate(PluginManifest manifest) => const [
    PackageError(PackageErrorCode.manifestInvalidField, field: 'id'),
  ];
}
