/// RFC 8785 JSON Canonicalization Scheme (JCS).
///
/// The manifest hash and the publisher signature are computed over these
/// bytes, so two manifests that differ only in key order or whitespace verify
/// identically, and the bytes a publisher signed are reproducible by any
/// conforming implementation:
///
/// * object members sorted by the UTF-16 code units of their keys;
/// * no insignificant whitespace;
/// * strings escaped exactly as ECMAScript `JSON.stringify` does for
///   well-formed strings (`\"`, `\\`, `\b`, `\t`, `\n`, `\f`, `\r`, other
///   controls as lowercase `\u00xx`, everything else literal);
/// * numbers formatted as ECMAScript `Number.prototype.toString`;
/// * UTF-8 output.
///
/// Values JCS cannot represent are rejected with [CanonicalJsonException]
/// rather than silently changed: NaN and infinities, strings with lone
/// surrogates, map keys that are not strings, objects of other types, and
/// integers beyond the IEEE-754 safe range (their value would be rounded).
library;

import 'dart:convert';
import 'dart:typed_data';

/// Thrown when a value has no RFC 8785 representation.
class CanonicalJsonException implements Exception {
  const CanonicalJsonException(this.message);

  final String message;

  @override
  String toString() => 'CanonicalJsonException: $message';
}

/// Largest integer magnitude accepted for an `int` (2^53 - 1).
const int _maxSafeInteger = 9007199254740991;

/// The RFC 8785 canonical form of [value] as UTF-8 bytes.
///
/// [value] is built from `null`, `bool`, `num`, `String`, `List` and `Map`
/// with `String` keys (what `decodeStrictJson` produces).
Uint8List canonicalJson(Object? value) =>
    Uint8List.fromList(utf8.encode(canonicalJsonString(value)));

/// The RFC 8785 canonical form of [value] as a string (see [canonicalJson]).
String canonicalJsonString(Object? value) {
  final out = StringBuffer();
  _write(out, value, '');
  return out.toString();
}

void _write(StringBuffer out, Object? value, String path) {
  switch (value) {
    case null:
      out.write('null');
    case true:
      out.write('true');
    case false:
      out.write('false');
    case int():
      if (value > _maxSafeInteger || value < -_maxSafeInteger) {
        throw CanonicalJsonException(
          'integer $value at ${_where(path)} is outside the exactly '
          'representable range',
        );
      }
      out.write(value.toString());
    case double():
      if (!value.isFinite) {
        throw CanonicalJsonException(
          'number $value at ${_where(path)} has no JSON form',
        );
      }
      out.write(formatEcmaScriptNumber(value));
    case String():
      _writeString(out, value, path);
    case List<Object?>():
      out.write('[');
      for (var i = 0; i < value.length; i++) {
        if (i > 0) out.write(',');
        _write(out, value[i], '$path[$i]');
      }
      out.write(']');
    case Map<Object?, Object?>():
      final keys = <String>[];
      for (final key in value.keys) {
        if (key is! String) {
          throw CanonicalJsonException(
            'key $key at ${_where(path)} is not a string',
          );
        }
        keys.add(key);
      }
      keys.sort(compareUtf16);
      out.write('{');
      for (var i = 0; i < keys.length; i++) {
        if (i > 0) out.write(',');
        final key = keys[i];
        final child = path.isEmpty ? key : '$path.$key';
        _writeString(out, key, child);
        out.write(':');
        _write(out, value[key], child);
      }
      out.write('}');
    default:
      throw CanonicalJsonException(
        'value of type ${value.runtimeType} at ${_where(path)} has no JSON '
        'form',
      );
  }
}

String _where(String path) => path.isEmpty ? 'the top level' : path;

/// Orders strings by their UTF-16 code units, as RFC 8785 section 3.2.3
/// requires (not by code point or locale).
int compareUtf16(String a, String b) {
  final n = a.length < b.length ? a.length : b.length;
  for (var i = 0; i < n; i++) {
    final d = a.codeUnitAt(i) - b.codeUnitAt(i);
    if (d != 0) return d;
  }
  return a.length - b.length;
}

const _hexDigits = '0123456789abcdef';

void _writeString(StringBuffer out, String s, String path) {
  out.write('"');
  for (var i = 0; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    switch (c) {
      case 0x22:
        out.write(r'\"');
      case 0x5C:
        out.write(r'\\');
      case 0x08:
        out.write(r'\b');
      case 0x09:
        out.write(r'\t');
      case 0x0A:
        out.write(r'\n');
      case 0x0C:
        out.write(r'\f');
      case 0x0D:
        out.write(r'\r');
      default:
        if (c < 0x20) {
          out
            ..write(r'\u00')
            ..write(_hexDigits[c >> 4])
            ..write(_hexDigits[c & 0xF]);
        } else if (c >= 0xD800 && c <= 0xDBFF) {
          final next = i + 1 < s.length ? s.codeUnitAt(i + 1) : 0;
          if (next < 0xDC00 || next > 0xDFFF) _loneSurrogate(path);
          out.writeCharCode(c);
          out.writeCharCode(next);
          i++;
        } else if (c >= 0xDC00 && c <= 0xDFFF) {
          _loneSurrogate(path);
        } else {
          out.writeCharCode(c);
        }
    }
  }
  out.write('"');
}

Never _loneSurrogate(String path) => throw CanonicalJsonException(
  'string at ${_where(path)} contains a lone surrogate',
);

/// Formats a finite [value] exactly as ECMAScript `Number.prototype.toString`
/// (ECMA-262 Number::toString with radix 10), which RFC 8785 section 3.2.2.3
/// adopts.
///
/// Dart's `double.toString` picks the same shortest round-trip digits but
/// lays them out differently (`100.0` for 100, `-0.0` for negative zero), so
/// only the digits are taken from Dart and the layout follows ECMA-262:
///
/// * k digits `s`, decimal exponent n (value = 0.s x 10^n);
/// * k <= n <= 21: digits followed by n - k zeros;
/// * 0 < n <= 21: decimal point after n digits;
/// * -6 < n <= 0: `0.`, -n zeros, digits;
/// * otherwise exponential: `d[.ddd]e+/-(n-1)`.
///
/// Negative zero formats as `0`. Throws [CanonicalJsonException] for NaN and
/// infinities.
String formatEcmaScriptNumber(double value) {
  if (!value.isFinite) {
    throw CanonicalJsonException('number $value has no JSON form');
  }
  if (value == 0) return '0'; // covers -0.0
  if (value < 0) return '-${formatEcmaScriptNumber(-value)}';

  // Shortest round-trip digits: "d.ddde+x" or "de-x".
  final exp = value.toStringAsExponential();
  final ePos = exp.indexOf('e');
  final mantissa = exp.substring(0, ePos);
  final digits = mantissa.replaceFirst('.', '');
  final k = digits.length;
  final n = int.parse(exp.substring(ePos + 1)) + 1;

  if (k <= n && n <= 21) return digits + '0' * (n - k);
  if (0 < n && n <= 21) {
    return '${digits.substring(0, n)}.${digits.substring(n)}';
  }
  if (-6 < n && n <= 0) return '0.${'0' * -n}$digits';
  final e = n - 1;
  final sign = e < 0 ? '-' : '+';
  final head = k == 1 ? digits : '${digits[0]}.${digits.substring(1)}';
  return '${head}e$sign${e.abs()}';
}
