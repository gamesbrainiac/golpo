/// Punycode (RFC 3492), the encoding behind IDNA A-labels (`xn--...`).
///
/// Pure Dart, no tables. Both directions work on whole labels without the
/// `xn--` prefix and return null instead of throwing on anything they cannot
/// represent (overflow, invalid digits, code points above U+10FFFF or in the
/// surrogate range), so callers fail closed.
library;

const _base = 36;
const _tMin = 1;
const _tMax = 26;
const _skew = 38;
const _damp = 700;
const _initialBias = 72;
const _initialN = 0x80;
const _delimiter = 0x2D; // '-'

/// Largest value the encoder and decoder let an intermediate reach; RFC 3492
/// section 6.4 requires detecting overflow, and 2^31 - 1 matches the reference
/// implementation's 32-bit limit on every platform Dart runs on.
const _maxInt = 0x7FFFFFFF;

int _adapt(int delta, int numPoints, bool firstTime) {
  var d = firstTime ? delta ~/ _damp : delta >> 1;
  d += d ~/ numPoints;
  var k = 0;
  while (d > ((_base - _tMin) * _tMax) >> 1) {
    d ~/= _base - _tMin;
    k += _base;
  }
  return k + (_base - _tMin + 1) * d ~/ (d + _skew);
}

int _digitToChar(int d) => d < 26 ? 0x61 + d : 0x30 + d - 26;

int? _charToDigit(int c) {
  if (c >= 0x30 && c <= 0x39) return c - 0x30 + 26;
  if (c >= 0x41 && c <= 0x5A) return c - 0x41;
  if (c >= 0x61 && c <= 0x7A) return c - 0x61;
  return null;
}

bool _isScalar(int c) => c >= 0 && c <= 0x10FFFF && (c < 0xD800 || c > 0xDFFF);

/// Encodes the Unicode [input] label as Punycode (lowercase digits, no
/// `xn--` prefix), or returns null when it cannot be encoded.
///
/// Basic (ASCII) code points are copied as given, so callers lowercase them
/// first. Unpaired surrogates in [input] make it fail.
String? punycodeEncode(String input) {
  final cps = input.runes.toList();
  if (!cps.every(_isScalar)) return null;
  final out = <int>[
    for (final c in cps)
      if (c < 0x80) c,
  ];
  final basicCount = out.length;
  var handled = basicCount;
  if (basicCount > 0) out.add(_delimiter);

  var n = _initialN;
  var delta = 0;
  var bias = _initialBias;
  while (handled < cps.length) {
    var m = _maxInt;
    for (final c in cps) {
      if (c >= n && c < m) m = c;
    }
    if (m - n > (_maxInt - delta) ~/ (handled + 1)) return null;
    delta += (m - n) * (handled + 1);
    n = m;
    for (final c in cps) {
      if (c < n) {
        if (++delta > _maxInt) return null;
      }
      if (c == n) {
        var q = delta;
        for (var k = _base; ; k += _base) {
          final t = k <= bias
              ? _tMin
              : k >= bias + _tMax
              ? _tMax
              : k - bias;
          if (q < t) break;
          out.add(_digitToChar(t + (q - t) % (_base - t)));
          q = (q - t) ~/ (_base - t);
        }
        out.add(_digitToChar(q));
        bias = _adapt(delta, handled + 1, handled == basicCount);
        delta = 0;
        handled++;
      }
    }
    delta++;
    n++;
  }
  return String.fromCharCodes(out);
}

/// Decodes the Punycode [input] (no `xn--` prefix) to a Unicode label, or
/// returns null when it is not valid Punycode.
///
/// Uppercase digits are accepted as RFC 3492 allows; callers that need the
/// canonical form re-encode the result and compare.
String? punycodeDecode(String input) {
  final units = input.codeUnits;
  if (units.any((c) => c >= 0x80)) return null;
  final b = units.lastIndexOf(_delimiter);
  final out = <int>[if (b > 0) ...units.sublist(0, b)];
  var n = _initialN;
  var i = 0;
  var bias = _initialBias;
  var pos = b > 0 ? b + 1 : 0;
  while (pos < units.length) {
    final oldI = i;
    var w = 1;
    for (var k = _base; ; k += _base) {
      if (pos >= units.length) return null;
      final digit = _charToDigit(units[pos++]);
      if (digit == null) return null;
      if (digit > (_maxInt - i) ~/ w) return null;
      i += digit * w;
      final t = k <= bias
          ? _tMin
          : k >= bias + _tMax
          ? _tMax
          : k - bias;
      if (digit < t) break;
      if (w > _maxInt ~/ (_base - t)) return null;
      w *= _base - t;
    }
    final length = out.length + 1;
    bias = _adapt(i - oldI, length, oldI == 0);
    if (i ~/ length > _maxInt - n) return null;
    n += i ~/ length;
    i %= length;
    if (!_isScalar(n) || n < _initialN) return null;
    out.insert(i, n);
    i++;
  }
  return String.fromCharCodes(out);
}
