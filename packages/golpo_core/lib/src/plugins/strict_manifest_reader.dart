/// Strict reading of `manifest.json` bytes (task 1.5 of add-plugin-runtime).
///
/// The manifest hash and the publisher signature cover the canonical form of
/// the manifest (see `canonical_json.dart`). If the host's JSON reader accepted
/// input that another reader interprets differently (a duplicate key where one
/// reader keeps the first value and another the last, a byte sequence one
/// decoder repairs and another rejects) a signed manifest could mean two
/// things. This reader therefore accepts exactly RFC 8259 JSON in strict UTF-8
/// and nothing else:
///
/// * the bytes must be well-formed UTF-8 (RFC 3629): no overlong forms, no
///   encoded surrogates, nothing above U+10FFFF, no truncated sequences;
/// * a leading byte order mark is rejected (RFC 8259 section 8.1 forbids
///   emitting one; the design is silent, so the strict choice is made here);
/// * duplicate object keys are rejected at any depth, compared after
///   unescaping, so `"a"` and `"\u0061"` collide;
/// * escaped lone surrogates (`"\ud800"`) are rejected, as I-JSON (RFC 7493)
///   and RFC 8785 require;
/// * no comments, trailing commas, `NaN`/`Infinity`, leading zeros, single
///   quotes or data after the top-level value;
/// * integers must lie within the IEEE-754 safe-integer range and other
///   numbers must be finite, so every reader agrees on the value.
library;

import 'manifest_parser.dart';
import 'package_error.dart';

/// Largest accepted manifest, in bytes (256 KB, plugin-package spec:
/// "the manifest SHALL NOT exceed 256 KB").
const int maxManifestBytes = 256 * 1024;

/// Deepest accepted nesting of arrays and objects (the top-level object is
/// depth 1). A real manifest nests at most 4 deep; 32 matches the depth limit
/// of the plugin result serializer (design D5).
const int maxManifestDepth = 32;

/// Largest integer magnitude a JSON number may have without a fraction or
/// exponent: 2^53 - 1 (ECMAScript `Number.MAX_SAFE_INTEGER`).
const int maxSafeInteger = 9007199254740991;

/// A strict-read failure, carrying the [PackageError] to report.
class StrictJsonException implements Exception {
  const StrictJsonException(this.error);

  final PackageError error;

  @override
  String toString() => 'StrictJsonException($error)';
}

/// Reads manifest [bytes] strictly and parses the result into a
/// [ManifestParseResult]: the one entry point for "bytes in, manifest or
/// errors out".
///
/// Oversized input yields `package.too-large`; bad UTF-8 (or a BOM) yields
/// `manifest.invalid-encoding`; a repeated key yields
/// `manifest.duplicate-key`; any other syntax problem, excessive nesting or a
/// non-object top level yields `manifest.malformed`. Structural and semantic
/// checks then run as in [parseManifestJson].
ManifestParseResult readManifestBytes(
  List<int> bytes, {
  List<ManifestValidator> validators = const [],
}) {
  final Object? decoded;
  try {
    decoded = decodeStrictJson(bytes);
  } on StrictJsonException catch (e) {
    return ManifestRejected([e.error]);
  }
  if (decoded is! Map<String, Object?>) {
    return ManifestRejected([
      const PackageError(
        PackageErrorCode.manifestMalformed,
        detail: 'top level is not an object',
      ),
    ]);
  }
  return parseManifestJson(decoded, validators: validators);
}

/// Decodes [bytes] as strict JSON (see the library documentation) into
/// `Map<String, Object?>`, `List<Object?>`, `String`, `int` (literals without
/// fraction or exponent), `double`, `bool` or `null`.
///
/// Throws [StrictJsonException] on any violation.
Object? decodeStrictJson(
  List<int> bytes, {
  int maxBytes = maxManifestBytes,
  int maxDepth = maxManifestDepth,
}) {
  if (bytes.length > maxBytes) {
    throw StrictJsonException(
      PackageError(
        PackageErrorCode.packageTooLarge,
        field: 'manifest.json',
        detail: 'manifest is ${bytes.length} bytes, limit is $maxBytes',
      ),
    );
  }
  final text = decodeStrictUtf8(bytes);
  return _Parser(text, maxDepth).parseDocument();
}

/// Decodes [bytes] as strict UTF-8 (RFC 3629), rejecting a leading byte order
/// mark. Throws [StrictJsonException] with `manifest.invalid-encoding`.
String decodeStrictUtf8(List<int> bytes) {
  Never fail(int offset, String why) => throw StrictJsonException(
    PackageError(
      PackageErrorCode.manifestInvalidEncoding,
      detail: '$why at byte $offset',
    ),
  );

  if (bytes.length >= 3 &&
      bytes[0] == 0xEF &&
      bytes[1] == 0xBB &&
      bytes[2] == 0xBF) {
    fail(0, 'byte order mark');
  }
  final units = <int>[];
  var i = 0;
  while (i < bytes.length) {
    final b0 = bytes[i];
    if (b0 < 0 || b0 > 0xFF) fail(i, 'value is not a byte');
    if (b0 < 0x80) {
      units.add(b0);
      i += 1;
      continue;
    }
    // Lead byte ranges and the allowed range of the first continuation byte
    // (RFC 3629 section 4), which excludes overlong forms, surrogates and
    // code points above U+10FFFF.
    final int length;
    var lo = 0x80;
    var hi = 0xBF;
    if (b0 >= 0xC2 && b0 <= 0xDF) {
      length = 2;
    } else if (b0 >= 0xE0 && b0 <= 0xEF) {
      length = 3;
      if (b0 == 0xE0) lo = 0xA0; // overlong
      if (b0 == 0xED) hi = 0x9F; // UTF-16 surrogates
    } else if (b0 >= 0xF0 && b0 <= 0xF4) {
      length = 4;
      if (b0 == 0xF0) lo = 0x90; // overlong
      if (b0 == 0xF4) hi = 0x8F; // above U+10FFFF
    } else {
      fail(i, 'invalid lead byte 0x${b0.toRadixString(16)}');
    }
    if (i + length > bytes.length) fail(i, 'truncated sequence');
    var cp = b0 & (0xFF >> (length + 1));
    for (var k = 1; k < length; k++) {
      final b = bytes[i + k];
      final min = k == 1 ? lo : 0x80;
      final max = k == 1 ? hi : 0xBF;
      if (b < min || b > max) fail(i + k, 'invalid continuation byte');
      cp = (cp << 6) | (b & 0x3F);
    }
    if (cp >= 0x10000) {
      final v = cp - 0x10000;
      units
        ..add(0xD800 | (v >> 10))
        ..add(0xDC00 | (v & 0x3FF));
    } else {
      units.add(cp);
    }
    i += length;
  }
  return String.fromCharCodes(units);
}

class _Parser {
  _Parser(this._s, this._maxDepth);

  final String _s;
  final int _maxDepth;
  int _pos = 0;

  Never _fail(String why, {PackageErrorCode? code, String? field}) =>
      throw StrictJsonException(
        PackageError(
          code ?? PackageErrorCode.manifestMalformed,
          field: field,
          detail: '$why at offset $_pos',
        ),
      );

  Object? parseDocument() {
    _skipWhitespace();
    final value = _value(0, '');
    _skipWhitespace();
    if (_pos != _s.length) _fail('unexpected data after the JSON value');
    return value;
  }

  void _skipWhitespace() {
    while (_pos < _s.length) {
      final c = _s.codeUnitAt(_pos);
      if (c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D) {
        _pos++;
      } else {
        return;
      }
    }
  }

  int _peek() {
    if (_pos >= _s.length) _fail('unexpected end of input');
    return _s.codeUnitAt(_pos);
  }

  void _expect(int c, String what) {
    if (_peek() != c) _fail('expected $what');
    _pos++;
  }

  Object? _value(int depth, String path) {
    final c = _peek();
    switch (c) {
      case 0x7B: // {
        return _object(depth + 1, path);
      case 0x5B: // [
        return _array(depth + 1, path);
      case 0x22: // "
        return _string();
      case 0x74: // t
        _literal('true');
        return true;
      case 0x66: // f
        _literal('false');
        return false;
      case 0x6E: // n
        _literal('null');
        return null;
      default:
        if (c == 0x2D || (c >= 0x30 && c <= 0x39)) return _number();
        _fail('unexpected character');
    }
  }

  void _literal(String word) {
    if (!_s.startsWith(word, _pos)) _fail('invalid literal');
    _pos += word.length;
  }

  void _checkDepth(int depth) {
    if (depth > _maxDepth) _fail('nesting deeper than $_maxDepth');
  }

  Map<String, Object?> _object(int depth, String path) {
    _checkDepth(depth);
    _pos++; // {
    final map = <String, Object?>{};
    _skipWhitespace();
    if (_peek() == 0x7D) {
      _pos++;
      return map;
    }
    while (true) {
      _skipWhitespace();
      if (_peek() != 0x22) _fail('expected a string key');
      final keyStart = _pos;
      final key = _string();
      final field = path.isEmpty ? key : '$path.$key';
      if (map.containsKey(key)) {
        _pos = keyStart;
        _fail(
          'duplicate key "$key"',
          code: PackageErrorCode.manifestDuplicateKey,
          field: field,
        );
      }
      _skipWhitespace();
      _expect(0x3A, '":"');
      _skipWhitespace();
      map[key] = _value(depth, field);
      _skipWhitespace();
      final c = _peek();
      _pos++;
      if (c == 0x7D) return map;
      if (c != 0x2C) {
        _pos--;
        _fail('expected "," or "}"');
      }
    }
  }

  List<Object?> _array(int depth, String path) {
    _checkDepth(depth);
    _pos++; // [
    final list = <Object?>[];
    _skipWhitespace();
    if (_peek() == 0x5D) {
      _pos++;
      return list;
    }
    while (true) {
      _skipWhitespace();
      list.add(_value(depth, '$path[${list.length}]'));
      _skipWhitespace();
      final c = _peek();
      _pos++;
      if (c == 0x5D) return list;
      if (c != 0x2C) {
        _pos--;
        _fail('expected "," or "]"');
      }
    }
  }

  String _string() {
    _pos++; // opening quote
    final units = <int>[];
    while (true) {
      final c = _peek();
      _pos++;
      if (c == 0x22) break;
      if (c < 0x20) {
        _pos--;
        _fail('unescaped control character in string');
      }
      if (c != 0x5C) {
        units.add(c);
        continue;
      }
      final e = _peek();
      _pos++;
      switch (e) {
        case 0x22 || 0x5C || 0x2F:
          units.add(e);
        case 0x62:
          units.add(0x08);
        case 0x66:
          units.add(0x0C);
        case 0x6E:
          units.add(0x0A);
        case 0x72:
          units.add(0x0D);
        case 0x74:
          units.add(0x09);
        case 0x75:
          units.add(_hex4());
        default:
          _pos--;
          _fail('invalid escape');
      }
    }
    _checkSurrogates(units);
    return String.fromCharCodes(units);
  }

  int _hex4() {
    if (_pos + 4 > _s.length) _fail('truncated \\u escape');
    var v = 0;
    for (var k = 0; k < 4; k++) {
      final c = _s.codeUnitAt(_pos + k);
      final int d;
      if (c >= 0x30 && c <= 0x39) {
        d = c - 0x30;
      } else if (c >= 0x41 && c <= 0x46) {
        d = c - 0x41 + 10;
      } else if (c >= 0x61 && c <= 0x66) {
        d = c - 0x61 + 10;
      } else {
        _fail('invalid \\u escape');
      }
      v = (v << 4) | d;
    }
    _pos += 4;
    return v;
  }

  /// Rejects lone surrogates produced by `\u` escapes (the UTF-8 decoder
  /// already guarantees literal text is well formed).
  void _checkSurrogates(List<int> units) {
    for (var i = 0; i < units.length; i++) {
      final u = units[i];
      if (u >= 0xD800 && u <= 0xDBFF) {
        if (i + 1 < units.length &&
            units[i + 1] >= 0xDC00 &&
            units[i + 1] <= 0xDFFF) {
          i++;
          continue;
        }
        _fail('lone surrogate', code: PackageErrorCode.manifestInvalidEncoding);
      }
      if (u >= 0xDC00 && u <= 0xDFFF) {
        _fail('lone surrogate', code: PackageErrorCode.manifestInvalidEncoding);
      }
    }
  }

  bool _isDigit(int c) => c >= 0x30 && c <= 0x39;

  bool _atDigit() => _pos < _s.length && _isDigit(_s.codeUnitAt(_pos));

  num _number() {
    final start = _pos;
    if (_s.codeUnitAt(_pos) == 0x2D) _pos++;
    if (!_atDigit()) _fail('invalid number');
    if (_s.codeUnitAt(_pos) == 0x30) {
      _pos++;
      if (_atDigit()) _fail('leading zero in number');
    } else {
      while (_atDigit()) {
        _pos++;
      }
    }
    var integral = true;
    if (_pos < _s.length && _s.codeUnitAt(_pos) == 0x2E) {
      integral = false;
      _pos++;
      if (!_atDigit()) _fail('invalid fraction');
      while (_atDigit()) {
        _pos++;
      }
    }
    if (_pos < _s.length && (_s.codeUnitAt(_pos) | 0x20) == 0x65) {
      integral = false;
      _pos++;
      if (_pos < _s.length &&
          (_s.codeUnitAt(_pos) == 0x2B || _s.codeUnitAt(_pos) == 0x2D)) {
        _pos++;
      }
      if (!_atDigit()) _fail('invalid exponent');
      while (_atDigit()) {
        _pos++;
      }
    }
    final literal = _s.substring(start, _pos);
    if (integral) {
      // More than 16 digits is always outside the safe range; checking the
      // length first keeps int.parse from overflowing.
      final digits = literal.startsWith('-')
          ? literal.length - 1
          : literal.length;
      final value = digits <= 16 ? int.parse(literal) : null;
      if (value == null || value.abs() > maxSafeInteger) {
        _pos = start;
        _fail('integer outside the exactly representable range');
      }
      return value;
    }
    final value = double.parse(literal);
    if (!value.isFinite) {
      _pos = start;
      _fail('number out of range');
    }
    return value;
  }
}
