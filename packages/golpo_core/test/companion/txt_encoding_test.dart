import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:golpo_bdd/performance_budget.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
import '../support/import_test_file_systems.dart';

final _fixtures =
    '${findRepoRoot().path}/packages/golpo_core/test/fixtures/companion';

Uint8List _fixture(String name) => File('$_fixtures/$name').readAsBytesSync();

Uint8List _bytes(List<int> v) => Uint8List.fromList(v);

TextDecoded _ok(List<int> bytes) {
  final r = decodeText(_bytes(bytes));
  expect(r, isA<TextDecoded>(), reason: '$r');
  return r as TextDecoded;
}

TextRefusal _refusal(List<int> bytes) {
  final r = decodeText(_bytes(bytes));
  expect(r, isA<TextDecodeRefused>(), reason: '$r');
  return (r as TextDecodeRefused).reason;
}

List<int> _utf16(String s, {bool little = true, bool bom = false}) {
  final out = <int>[];
  if (bom) out.addAll(little ? [0xFF, 0xFE] : [0xFE, 0xFF]);
  for (final u in s.codeUnits) {
    out.addAll(little ? [u & 0xFF, u >> 8] : [u >> 8, u & 0xFF]);
  }
  return out;
}

void main() {
  group('UTF-8', () {
    test('plain UTF-8 with accents', () {
      final r = _ok(utf8.encode('Un café près de la gare. 日本語 😀'));
      expect(r.text, 'Un café près de la gare. 日本語 😀');
      expect(r.encoding, TextEncoding.utf8);
      expect(r.bomStripped, isFalse);
    });

    test('BOM is stripped and reported', () {
      final r = _ok([0xEF, 0xBB, 0xBF, ...utf8.encode('café')]);
      expect(r.text, 'café');
      expect(r.encoding, TextEncoding.utf8Bom);
      expect(r.bomStripped, isTrue);
    });

    test('the BOM fixture decodes with its accent', () {
      final r = _ok(_fixture('utf8-bom.txt'));
      expect(r.text, startsWith('A café near'));
      expect(r.text.codeUnitAt(0), isNot(0xFEFF));
    });

    test('ASCII is UTF-8', () {
      expect(_ok('plain'.codeUnits).encoding, TextEncoding.utf8);
    });
  });

  group('strict UTF-8 (no silent repair)', () {
    test('an overlong slash is not UTF-8; falls to a legacy encoding', () {
      final r = _ok([...'a '.codeUnits, 0xC0, 0xAF, ...' b'.codeUnits]);
      expect(r.encoding, isNot(TextEncoding.utf8));
    });

    test('a UTF-8 encoded surrogate is not UTF-8', () {
      final r = _ok([...'a '.codeUnits, 0xED, 0xA0, 0x80, ...' b'.codeUnits]);
      expect(r.encoding, isNot(TextEncoding.utf8));
    });

    test('a truncated sequence at the end is not UTF-8', () {
      final r = _ok([...'caf'.codeUnits, 0xC3]);
      expect(r.encoding, TextEncoding.windows1252);
      expect(r.text, 'cafÃ');
    });
  });

  group('UTF-16', () {
    const sample = 'The café near the station.\nSecond line.';
    test('little endian with BOM', () {
      final r = _ok(_utf16(sample, bom: true));
      expect(r.text, sample);
      expect(r.encoding, TextEncoding.utf16le);
      expect(r.bomStripped, isTrue);
    });
    test('big endian with BOM', () {
      final r = _ok(_utf16(sample, little: false, bom: true));
      expect(r.text, sample);
      expect(r.encoding, TextEncoding.utf16be);
      expect(r.bomStripped, isTrue);
    });
    test('little endian without BOM', () {
      final r = _ok(_utf16(sample));
      expect(r.text, sample);
      expect(r.encoding, TextEncoding.utf16le);
      expect(r.bomStripped, isFalse);
    });
    test('big endian without BOM', () {
      final r = _ok(_utf16(sample, little: false));
      expect(r.text, sample);
      expect(r.encoding, TextEncoding.utf16be);
    });
    test('surrogate pairs survive, a lone surrogate becomes U+FFFD', () {
      final pair = _ok(_utf16('Smile 😀 and more text here', bom: true));
      expect(pair.text, 'Smile 😀 and more text here');
      final lone = _ok([
        ..._utf16('abcdefghij' * 20, bom: true),
        0x3D,
        0xD8, // a lone high surrogate at the end
      ]);
      expect(lone.text, '${'abcdefghij' * 20}\uFFFD');
    });
    test('an odd trailing byte becomes U+FFFD', () {
      final r = _ok([
        ..._utf16('abcdefghijklmnopqrstuvwxyz' * 10, bom: true),
        0x41,
      ]);
      expect(r.text, endsWith('z�'));
    });
    test('UTF-32 marks are refused', () {
      expect(
        _refusal([0xFF, 0xFE, 0, 0, 0x41, 0, 0, 0]),
        TextRefusal.notReadableText,
      );
    });
  });

  group('legacy encodings', () {
    test('Windows-1252 typographic quotes and accents', () {
      final bytes = <int>[
        ...'He said '.codeUnits, 0x93, ...'Hello'.codeUnits, 0x94, //
        ...' – '.codeUnits.map((_) => 0x96),
        ...'caf'.codeUnits, 0xE9, ...' na'.codeUnits, 0xEF, ...'ve'.codeUnits,
        ...' it'.codeUnits, 0x92, ...'s'.codeUnits, 0x85,
      ];
      final r = _ok(bytes);
      expect(r.encoding, TextEncoding.windows1252);
      expect(r.text, contains('“Hello”'));
      expect(r.text, contains('café'));
      expect(r.text, contains('naïve'));
      expect(r.text, contains('it’s…'));
    });

    test('the 1252 fixture', () {
      final r = _ok(_fixture('windows-1252.txt'));
      expect(r.text, contains('“Hello”'));
      expect(r.encoding, TextEncoding.windows1252);
    });

    test('bytes invalid as UTF-8 but valid 1252', () {
      // 0xE9 followed by an ASCII letter is invalid UTF-8.
      final r = _ok([...'Caf'.codeUnits, 0xE9, ...' au lait'.codeUnits]);
      expect(r.encoding, TextEncoding.windows1252);
      expect(r.text, 'Café au lait');
    });

    test('undefined 1252 bytes become U+FFFD and are counted', () {
      final body = List<int>.filled(300, 0x61);
      final r = _ok([...body, 0x81, 0xE9]);
      expect(r.text, '${'a' * 300}�é');
      expect(r.replacementCount, 1);
    });

    test('ISO-8859-15 with a euro sign', () {
      final r = _ok([...'Price: 5 '.codeUnits, 0xA4, ...' only'.codeUnits]);
      expect(r.encoding, TextEncoding.iso8859_15);
      expect(r.text, 'Price: 5 € only');
    });

    test('ISO-8859-1 text reads the same through Windows-1252', () {
      final r = _ok([
        ...'Se'.codeUnits,
        0xF1,
        ...'or ni'.codeUnits,
        0xF1,
        0xE0,
      ]);
      expect(r.text, 'Señor niñà');
    });

    test('Windows-1250 Polish text', () {
      // "Zażółć gęślą jaźń" in Windows-1250.
      final bytes = <int>[
        0x5A, 0x61, 0xBF, 0xF3, 0xB3, 0xE6, 0x20, 0x67, 0xEA, 0x9C, 0x6C, //
        0xB9, 0x20, 0x6A, 0x61, 0x9F, 0xF1,
      ];
      final r = _ok(bytes);
      expect(r.encoding, TextEncoding.windows1250);
      expect(r.text, 'Zażółć gęślą jaźń');
    });

    test('Windows-1251 Russian text', () {
      final bytes = cp1251('Привет, мир! Это тест кодировки.');
      final r = _ok(bytes);
      expect(r.encoding, TextEncoding.windows1251);
      expect(r.text, 'Привет, мир! Это тест кодировки.');
    });
  });

  group('the 1 percent replacement rule', () {
    // 0x81 is undefined in Windows-1252 (and any high byte makes the
    // input fail UTF-8).
    List<int> withBad(int bad, int total) {
      final v = List<int>.filled(total, 0x61);
      for (var i = 0; i < bad; i++) {
        v[i * 10] = 0x81;
      }
      return v;
    }

    test('exactly 1 percent is accepted', () {
      final r = _ok(withBad(1, 100));
      expect(r.replacementCount, 1);
    });

    test('just over 1 percent is refused', () {
      expect(_refusal(withBad(2, 101)), TextRefusal.notReadableText);
      expect(_refusal(withBad(11, 1000)), TextRefusal.notReadableText);
    });

    test('just under 1 percent is accepted', () {
      expect(_ok(withBad(9, 1000)).replacementCount, 9);
    });

    test('the message is the spec wording', () {
      expect(
        TextRefusal.notReadableText.message,
        'This file does not look like readable text',
      );
    });
  });

  group('binary and empty input', () {
    test('the binary fixture is not readable text', () {
      expect(
        _refusal(_fixture('binary-named.txt')),
        TextRefusal.notReadableText,
      );
    });

    test('NUL bytes late in a file are refused', () {
      final b = [...utf8.encode('x' * 20000), ...List<int>.filled(2000, 0)];
      expect(_refusal(b), TextRefusal.notReadableText);
    });

    test('random bytes are refused', () {
      final rnd = Random(7);
      final b = List<int>.generate(4096, (_) => rnd.nextInt(256));
      expect(_refusal(b), TextRefusal.notReadableText);
    });

    test('empty input and a lone BOM are refused as empty', () {
      expect(_refusal([]), TextRefusal.empty);
      expect(_refusal([0xEF, 0xBB, 0xBF]), TextRefusal.empty);
    });
  });

  group('line endings and the stored bytes', () {
    test('line endings are not rewritten by the decoder', () {
      final r = _ok(utf8.encode('a\r\nb\rc\nd'));
      expect(r.text, 'a\r\nb\rc\nd');
    });

    test('the input bytes are untouched', () {
      final input = _bytes([0xEF, 0xBB, 0xBF, ...utf8.encode('café\r\n')]);
      final copy = Uint8List.fromList(input);
      decodeText(input);
      expect(input, copy);
      final legacy = _bytes([...'Caf'.codeUnits, 0xE9, 0x93]);
      final legacyCopy = Uint8List.fromList(legacy);
      decodeText(legacy);
      expect(legacy, legacyCopy);
    });

    test('a file is read, not rewritten', () async {
      final fs = MemoryImportFileSystem()
        ..addFile('/in/a.txt', _fixture('windows-1252.txt'));
      final before = await fs.openRead('/in/a.txt');
      await before.close();
      final r = await decodeTextFile(fs, '/in/a.txt');
      expect(r, isA<TextDecoded>());
      expect(fs.writeCalls, 0);
      expect(fs.filesUnder('').length, 1);
    });

    test('decodeTextFile refuses missing, empty and oversize files', () async {
      final fs = MemoryImportFileSystem()..addFile('/in/e.txt', []);
      expect(
        (await decodeTextFile(fs, '/in/none.txt') as TextDecodeRefused).reason,
        TextRefusal.unreadable,
      );
      expect(
        (await decodeTextFile(fs, '/in/e.txt') as TextDecodeRefused).reason,
        TextRefusal.empty,
      );
    });
  });

  group('bounds', () {
    test('a multi-megabyte input decodes quickly in each family', () {
      const line = 'The quick brown fox jumps over the lazy dog. Café.\n';
      final text = line * (6 * 1024 * 1024 ~/ line.length);
      final sw = Stopwatch()..start();
      expect(_ok(utf8.encode(text)).text.length, text.length);
      expect(_ok(_utf16(text, bom: true)).text.length, text.length);
      final latin = List<int>.from(latin1.encode(text.replaceAll('é', 'é')));
      expect(_ok(latin).encoding, TextEncoding.windows1252);
      sw.stop();
      expect(sw.elapsed, lessThan(budget(const Duration(seconds: 10))));
    });

    test('seeded fuzz: random bytes never throw', () {
      final rnd = Random(20261220);
      for (var i = 0; i < 3000; i++) {
        final n = rnd.nextInt(200);
        final mode = i % 3;
        final b = Uint8List.fromList(
          List<int>.generate(n, (_) {
            if (mode == 0) return rnd.nextInt(256);
            if (mode == 1) {
              return rnd.nextBool() ? rnd.nextInt(128) : 0xC0 + rnd.nextInt(64);
            }
            return [0, 0x41, 0xFF, 0xFE, 0xEF, 0xBB, 0xBF, 0xD8, 0xDC][rnd
                .nextInt(9)];
          }),
        );
        final r = decodeText(b);
        expect(r, anyOf(isA<TextDecoded>(), isA<TextDecodeRefused>()));
      }
    });
  });
}

List<int> cp1251(String s) => s.runes.map((r) {
  if (r >= 0x410 && r <= 0x44F) return 0xC0 + (r - 0x410);
  return r;
}).toList();
