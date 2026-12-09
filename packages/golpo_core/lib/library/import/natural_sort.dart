/// Natural ordering of file and folder names.
library;

/// Compares two names the way people count: runs of ASCII digits compare as
/// numbers (`2` before `10`, `01` equals `1` in value), everything else
/// compares case-insensitively by Unicode code point.
///
/// Rules, in order:
/// 1. The names are split into digit runs and text runs and compared run by
///    run. A digit run sorts before a text run; a name that is a prefix of
///    another sorts first.
/// 2. Digit runs compare by numeric value without parsing (leading zeros
///    dropped, then length, then digits), so a run of any length is safe.
/// 3. Text runs compare after [String.toLowerCase], which is locale
///    independent; no accent folding or locale collation is applied, so the
///    order is the same on every device.
/// 4. When everything above is equal, fewer leading zeros first (`1` before
///    `01`), then the raw strings by code unit, so the order of two distinct
///    names is never undecided.
///
/// For file names use [compareFileNamesNaturally], which compares the stems
/// first so the dot of the extension does not affect the order.
int compareNatural(String a, String b) {
  final ta = _tokens(a);
  final tb = _tokens(b);
  final n = ta.length < tb.length ? ta.length : tb.length;
  for (var i = 0; i < n; i++) {
    final x = ta[i];
    final y = tb[i];
    if (x.isDigits != y.isDigits) return x.isDigits ? -1 : 1;
    final c = x.isDigits ? _compareDigits(x.text, y.text) : _compareText(x, y);
    if (c != 0) return c;
  }
  if (ta.length != tb.length) return ta.length < tb.length ? -1 : 1;
  // Equal in value: fewer leading zeros first, then raw order.
  for (var i = 0; i < n; i++) {
    if (!ta[i].isDigits) continue;
    final za = _leadingZeros(ta[i].text);
    final zb = _leadingZeros(tb[i].text);
    if (za != zb) return za < zb ? -1 : 1;
  }
  return a.compareTo(b).sign;
}

/// Compares two file names by [compareNatural] on the names without their
/// last extension, then on the whole names.
int compareFileNamesNaturally(String a, String b) {
  final c = compareNatural(_stem(a), _stem(b));
  return c != 0 ? c : compareNatural(a, b);
}

/// [names] in natural order (a new list).
List<String> naturalSorted(Iterable<String> names) =>
    [...names]..sort(compareNatural);

String _stem(String name) {
  final dot = name.lastIndexOf('.');
  return dot > 0 ? name.substring(0, dot) : name;
}

final class _Token {
  const _Token(this.text, this.isDigits);
  final String text;
  final bool isDigits;
}

bool _isDigit(int unit) => unit >= 0x30 && unit <= 0x39;

List<_Token> _tokens(String s) {
  final tokens = <_Token>[];
  var start = 0;
  while (start < s.length) {
    final digits = _isDigit(s.codeUnitAt(start));
    var end = start + 1;
    while (end < s.length && _isDigit(s.codeUnitAt(end)) == digits) {
      end++;
    }
    tokens.add(_Token(s.substring(start, end), digits));
    start = end;
  }
  return tokens;
}

int _leadingZeros(String digits) {
  var i = 0;
  while (i < digits.length - 1 && digits.codeUnitAt(i) == 0x30) {
    i++;
  }
  return i;
}

int _compareDigits(String a, String b) {
  final x = a.substring(_leadingZeros(a));
  final y = b.substring(_leadingZeros(b));
  if (x.length != y.length) return x.length < y.length ? -1 : 1;
  return x.compareTo(y).sign;
}

int _compareText(_Token a, _Token b) =>
    a.text.toLowerCase().compareTo(b.text.toLowerCase()).sign;
