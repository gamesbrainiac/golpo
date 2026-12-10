/// Secret redaction for plugin log entries (plugin-sandbox spec, "Secret
/// redaction in logs"), applied by `PluginLogStore` before an entry is
/// buffered for storage and again on export.
///
/// Two independent layers, both replacing what they hide with
/// [redactionMarker]:
///
/// 1. **Value-based**: every value the plugin's [SecretRegistry] holds
///    (secure-storage values, cookies and credentials the host handled for
///    it, content keys) is hidden wherever it occurs in the message, the
///    entry point or any key or string value of the fields, at any depth:
///    raw, percent-encoded (either hex case, also form-encoded spaces),
///    JSON-escaped (once or twice), base64 and base64url (padded or not,
///    alone or at any alignment inside a longer base64 run), and a text
///    that ends with the first `minRedactedSecretChars` or more characters
///    of one (a secret cut by truncation). See [SecretMatcher].
/// 2. **Pattern-based**, whatever the registry holds:
///    * `Authorization` and `Proxy-Authorization` values, keeping a known
///      scheme word (`Bearer [redacted]`); `Cookie` values keeping cookie
///      names; `Set-Cookie` values keeping the cookie name and well-formed
///      `Expires`, `Max-Age`, `Domain`, `Path`, `SameSite`, `Priority`,
///      `Secure`, `HttpOnly` and `Partitioned` attributes. Found in
///      header-like text (`Name: value`, any case and spacing, to the end of
///      the line or the enclosing quote), in JSON-like text
///      (`"Name": "value"`), in fields keyed by those names (any case, any
///      depth, string or list of strings), in `{name|key|header|field,
///      value|values}` pair objects and `[name, value]` tuples, and in curl
///      `-H`, `-b`/`--cookie` arguments.
///    * `name=value` pairs whose name is sensitive (see [isSensitiveName]):
///      URL queries and fragments, form bodies, `&amp;` separated text; the
///      name is kept, the value (up to `& # ;`, whitespace, a quote, `<`,
///      `>` or a backslash) is hidden.
///    * JSON-like text `"name": value` (also single-quoted or `\"`-escaped)
///      whose name is sensitive: the whole value, objects and arrays
///      included; `true`, `false` and `null` are kept.
///    * Fields whose key is sensitive: the whole value (except `null` and
///      booleans), whatever its type.
///    * URL userinfo: everything between `://` and the last `@` of the
///      authority.
///    * curl credentials: the argument of `-u`, `-U`, `--user`,
///      `--proxy-user` and `--oauth2-bearer`.
///    * Heuristics beyond the spec, kept conservative: a `Bearer` token of
///      at least 6 token68 characters anywhere in text, and JWTs (three
///      base64url segments, the first two starting `eyJ`).
///
/// Guarantees: [redact] never throws (anything unexpected withholds the
/// whole entry); output is idempotent (each string is rewritten until a
/// pass changes nothing, at most `maxRedactionPasses` times, otherwise it
/// becomes the marker); the marker never merges with neighbouring text into
/// a secret (a match touching a marker swallows the marker, and secrets
/// inside the marker are not registered); every scanner is linear and each
/// string has a hard work budget (`redactionWorkPerChar`); fields stay valid
/// JSON, keys made equal by redaction get a `#2`, `#3` suffix, nesting
/// beyond `maxRedactionDepth` becomes the marker, and when the JSON
/// encoding of the redacted fields would still contain a secret (for
/// example a numeric one) the fields are replaced by
/// `{"fields": "[redacted]"}`. Fields holding anything that is not JSON
/// (an object with `toJson`, a non-finite number) are dropped and the
/// message gets ` [fields omitted]`, as the store would do: their encoding
/// is not ours to scan.
///
/// Known limits: a secret split across two log entries (only a cut at the
/// end of an entry is caught); a secret the plugin transforms itself
/// (hashed, reversed, encrypted, re-encoded in a form not listed above,
/// interleaved with other characters); values never registered and not
/// matching a pattern rule (for example `password: x` with a colon in
/// prose); secrets shorter than `minRedactedSecretChars`; registered values
/// evicted after `maxRedactedSecretsPerPlugin` newer ones; free-text
/// credentials after a quote inside an unquoted header line (the value runs
/// to the end of the line, so this over-redacts rather than leaks).
/// Already stored rows are never rewritten: the store re-applies redaction
/// with the registry as it is then when it writes its buffer and on every
/// read (query, watch, export). [SecretRedactor.redactText] is also how the
/// runtime, the scheduler and the gateway hide secrets in plugin error and
/// fault texts (PLG-421).
library;

import 'dart:convert';

import '../policy.dart';
import '../runtime/host_bridge.dart';
import 'secret_registry.dart';

/// Redacts plugin log entries against a [SecretRegistry] and the pattern
/// rules described in this library's documentation.
final class SecretRedactor {
  SecretRedactor(this.secrets);

  /// Where the per-plugin secret values come from.
  final SecretRegistry secrets;

  int _workUnits = 0;

  /// Total scanning work spent so far (characters and automaton steps), for
  /// tests that bound the cost of adversarial input.
  int get workUnits => _workUnits;

  /// [entry] with every secret replaced by [redactionMarker]. Never throws:
  /// on any internal failure the whole entry is withheld.
  PluginLogEntry redact(PluginLogEntry entry) {
    try {
      final m = secrets.matcherFor(entry.pluginId);
      final entryPoint = entry.entryPoint;
      var message = entry.message;
      Map<String, Object?>? fields;
      final given = entry.fields;
      if (given != null) {
        try {
          fields = _fields(given, m);
        } on _NotJson {
          // Fields that are not JSON are dropped, as the store would.
          message = '$message [fields omitted]';
        }
      }
      return PluginLogEntry(
        pluginId: entry.pluginId,
        time: entry.time,
        level: entry.level,
        message: _text(message, m),
        fields: fields,
        callId: entry.callId,
        entryPoint: entryPoint == null ? null : _text(entryPoint, m),
        fromHost: entry.fromHost,
      );
    } on Object {
      return PluginLogEntry(
        pluginId: entry.pluginId,
        time: entry.time,
        level: entry.level,
        message: '[log entry withheld: redaction failed]',
        callId: entry.callId,
        fromHost: true,
      );
    }
  }

  /// [text] redacted as a log message of [pluginId] would be. Never throws.
  String redactText(String pluginId, String text) {
    try {
      return _text(text, secrets.matcherFor(pluginId));
    } on Object {
      return redactionMarker;
    }
  }

  String _text(String text, SecretMatcher m, [_HeaderKind? kind]) {
    var t = normaliseUtf16(text);
    for (var pass = 0; pass < maxRedactionPasses; pass++) {
      final work = RedactionWork(redactionWorkPerChar * (t.length + 16));
      try {
        final spans = <int>[];
        m.collect(t, spans, work);
        _rules(t, spans, work);
        if (kind != null) _headerValue(kind, t, 0, t.length, spans, work);
        final next = spans.isEmpty ? t : _apply(t, spans);
        if (next == t) return t;
        t = next;
      } on RedactionBudgetExceeded {
        return redactionMarker;
      } finally {
        _workUnits += work.used;
      }
    }
    // Did not settle: hide everything rather than risk a reassembled secret.
    return redactionMarker;
  }

  Map<String, Object?> _fields(Map<String, Object?> fields, SecretMatcher m) {
    const withheld = {'fields': redactionMarker};
    final out = _map(fields, m, 0);
    if (m.isEmpty) return out;
    // What is stored is the JSON encoding: make sure escaping did not form
    // a secret, and catch secrets held in numbers.
    try {
      final encoded = jsonEncode(out);
      final work = RedactionWork(redactionWorkPerChar * (encoded.length + 16));
      try {
        if (m.hasMatch(encoded, work)) return withheld;
      } finally {
        _workUnits += work.used;
      }
    } on Object {
      return withheld;
    }
    return out;
  }

  Object? _walk(Object? value, SecretMatcher m, int depth) {
    if (depth > maxRedactionDepth) return redactionMarker;
    return switch (value) {
      null || bool() || int() => value,
      final double d when d.isFinite => d,
      final String s => _text(s, m),
      final Map<String, Object?> map => _map(map, m, depth),
      final List<Object?> list => _list(list, m, depth),
      _ => throw const _NotJson(),
    };
  }

  Map<String, Object?> _map(
    Map<String, Object?> map,
    SecretMatcher m,
    int depth,
  ) {
    String? pairName;
    for (final MapEntry(:key, :value) in map.entries) {
      if (value is String && _pairNameKeys.contains(_normalise(key))) {
        pairName = value;
        break;
      }
    }
    final out = <String, Object?>{};
    for (final MapEntry(:key, :value) in map.entries) {
      final Object? redacted;
      if (pairName != null && _pairValueKeys.contains(_normalise(key))) {
        redacted = _byName(pairName, value, m, depth, json: false);
      } else {
        redacted = _byName(key, value, m, depth, json: true);
      }
      out[_uniqueKey(out, _text(key, m))] = redacted;
    }
    return out;
  }

  List<Object?> _list(List<Object?> list, SecretMatcher m, int depth) {
    if (list.length == 2 && list[0] is String) {
      final name = list[0] as String;
      final kind = _headerKindOf(name);
      if (kind != null || isSensitiveName(name, json: false)) {
        return [
          _text(name, m),
          kind == null ? _opaque(list[1]) : _headerField(kind, list[1], m),
        ];
      }
    }
    return [for (final e in list) _walk(e, m, depth + 1)];
  }

  Object? _byName(
    String name,
    Object? value,
    SecretMatcher m,
    int depth, {
    required bool json,
  }) {
    final kind = _headerKindOf(name);
    if (kind != null) return _headerField(kind, value, m);
    if (isSensitiveName(name, json: json)) return _opaque(value);
    return _walk(value, m, depth + 1);
  }

  Object? _headerField(_HeaderKind kind, Object? value, SecretMatcher m) =>
      switch (value) {
        final String s => _text(s, m, kind),
        final List<Object?> l => [
          for (final e in l) e is String ? _text(e, m, kind) : _opaque(e),
        ],
        _ => _opaque(value),
      };
}

/// A field value that is not JSON (never passed through: its encoding is
/// not ours to scan).
final class _NotJson implements Exception {
  const _NotJson();
}

/// Hides any value but `null` and booleans, which cannot carry a secret.
Object? _opaque(Object? value) =>
    value == null || value is bool ? value : redactionMarker;

String _uniqueKey(Map<String, Object?> out, String key) {
  if (!out.containsKey(key)) return key;
  for (var n = 2; ; n++) {
    final candidate = '$key#$n';
    if (!out.containsKey(candidate)) return candidate;
  }
}

/// Replaces every (start, end) range in [spans] with [redactionMarker].
///
/// A range inside an existing marker is ignored; a range partly overlapping
/// one grows to cover it, so a marker never stays glued to the remains of a
/// secret. Overlapping and touching ranges merge.
String _apply(String t, List<int> spans) {
  final markers = <int>[];
  for (var i = t.indexOf(redactionMarker); i >= 0;) {
    markers.add(i);
    i = t.indexOf(redactionMarker, i + redactionMarker.length);
  }
  int markerAt(int pos) {
    // The marker covering pos (start <= pos < start + length), or -1.
    var lo = 0;
    var hi = markers.length - 1;
    var found = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (markers[mid] <= pos) {
        found = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    if (found < 0) return -1;
    final start = markers[found];
    return pos < start + redactionMarker.length ? start : -1;
  }

  final ranges = <(int, int)>[];
  for (var k = 0; k + 1 < spans.length; k += 2) {
    var s = spans[k];
    var e = spans[k + 1];
    if (s < 0) s = 0;
    if (e > t.length) e = t.length;
    if (e <= s) continue;
    final inside = markerAt(s);
    if (inside >= 0 && e <= inside + redactionMarker.length) continue;
    if (inside >= 0) s = inside;
    final atEnd = markerAt(e - 1);
    if (atEnd >= 0) e = atEnd + redactionMarker.length;
    ranges.add((s, e));
  }
  if (ranges.isEmpty) return t;
  ranges.sort((a, b) => a.$1.compareTo(b.$1));
  final out = StringBuffer();
  var at = 0;
  var curS = ranges.first.$1;
  var curE = ranges.first.$2;
  void flushRange() {
    out
      ..write(t.substring(at, curS))
      ..write(redactionMarker);
    at = curE;
  }

  for (final (s, e) in ranges.skip(1)) {
    if (s <= curE) {
      if (e > curE) curE = e;
    } else {
      flushRange();
      curS = s;
      curE = e;
    }
  }
  flushRange();
  out.write(t.substring(at));
  return out.toString();
}

// ---------------------------------------------------------------------------
// Names.

/// Normalised names (ASCII lower case without `-`, `_`, `.`, spaces and
/// brackets) whose values are secret.
const Set<String> _sensitiveExact = {
  'accesstoken',
  'apikey',
  'auth',
  'authorization',
  'clientsecret',
  'code',
  'contentkey',
  'cookie',
  'cookies',
  'credential',
  'credentials',
  'idtoken',
  'jwt',
  'key',
  'otp',
  'passwd',
  'password',
  'privatekey',
  'proxyauthorization',
  'pwd',
  'refreshtoken',
  'secret',
  'session',
  'sessionid',
  'setcookie',
  'sid',
  'sig',
  'signature',
  'token',
};

/// Normalised name endings that make a name sensitive (`csrf_token`,
/// `X-Amz-Signature`, `x-api-key`, `JSESSIONID`, `user[password]`).
const List<String> _sensitiveSuffixes = [
  'credential',
  'credentials',
  'key',
  'passwd',
  'password',
  'secret',
  'sessid',
  'sessionid',
  'signature',
  'token',
];

/// Names not treated as sensitive as field keys (they are as query
/// parameters): `code` is mostly an error or status code and `key` a
/// structural word in fields. Their values still go through every other
/// rule.
const Set<String> _jsonExempt = {'code', 'key'};

/// Field keys naming the header or parameter in a pair object.
const Set<String> _pairNameKeys = {'name', 'key', 'header', 'field'};

/// Field keys holding the value in a pair object.
const Set<String> _pairValueKeys = {'value', 'values'};

/// Whether a parameter, field or JSON key called [name] holds a secret.
///
/// The name is compared in ASCII lower case without `-`, `_`, `.`, spaces
/// and brackets, so `access_token`, `accessToken`, `Access-Token` and
/// `data[access_token]` are all `accesstoken`. Sensitive: `token`,
/// `access_token`, `refresh_token`, `id_token`, `api_key`, `apikey`, `key`,
/// `secret`, `password`, `passwd`, `pwd`, `auth`, `signature`, `sig`,
/// `code`, `session`, `sid`, `jwt`, `otp`, `session_id`, `credential(s)`,
/// `authorization`, `proxy-authorization`, `cookie(s)`, `set-cookie`,
/// `client_secret`, `private_key`, `content_key`/`contentKey`, and any name
/// ending in `token`, `secret`, `password`, `passwd`, `key`, `signature`,
/// `credential(s)`, `sessionid` or `sessid`. With [json] (a field or JSON
/// key rather than a query parameter) `code` and `key` alone are not
/// sensitive.
bool isSensitiveName(String name, {required bool json}) {
  final n = _normalise(name);
  if (n.isEmpty) return false;
  if (json && _jsonExempt.contains(n)) return false;
  if (_sensitiveExact.contains(n)) return true;
  for (final s in _sensitiveSuffixes) {
    if (n.endsWith(s)) return true;
  }
  return false;
}

String _normalise(String name) {
  final n = name.length > redactionNormalisedNameChars
      ? name.substring(name.length - redactionNormalisedNameChars)
      : name;
  final out = StringBuffer();
  for (var i = 0; i < n.length; i++) {
    final c = n.codeUnitAt(i);
    if (c == 0x2D || c == 0x5F || c == 0x2E || c == 0x20) continue;
    if (c == 0x5B || c == 0x5D) continue;
    out.writeCharCode(_lower(c));
  }
  return out.toString();
}

enum _HeaderKind { auth, cookie, setCookie }

_HeaderKind? _headerKindOf(String name) => switch (_normalise(name)) {
  'authorization' || 'proxyauthorization' => _HeaderKind.auth,
  'cookie' => _HeaderKind.cookie,
  'setcookie' => _HeaderKind.setCookie,
  _ => null,
};

const List<(String, _HeaderKind)> _headerNames = [
  ('proxy-authorization', _HeaderKind.auth),
  ('authorization', _HeaderKind.auth),
  ('set-cookie', _HeaderKind.setCookie),
  ('cookie', _HeaderKind.cookie),
];

/// Authorization schemes whose word is kept in front of the marker.
const Set<String> _authSchemes = {
  'aws4-hmac-sha256',
  'basic',
  'bearer',
  'digest',
  'dpop',
  'hoba',
  'mutual',
  'negotiate',
  'ntlm',
  'oauth',
  'token',
};

// ---------------------------------------------------------------------------
// Character classes.

int _lower(int c) => c >= 0x41 && c <= 0x5A ? c + 32 : c;

bool _isAlnum(int c) =>
    (c >= 0x30 && c <= 0x39) ||
    (c >= 0x41 && c <= 0x5A) ||
    (c >= 0x61 && c <= 0x7A);

bool _isSpace(int c) => c == 0x20 || c == 0x09;

bool _isWs(int c) => c == 0x20 || (c >= 0x09 && c <= 0x0D);

bool _isEol(int c) => c == 0x0A || c == 0x0D;

bool _isHeaderNameChar(int c) => _isAlnum(c) || c == 0x2D || c == 0x5F;

bool _isParamNameChar(int c) =>
    _isAlnum(c) ||
    c == 0x5F ||
    c == 0x2D ||
    c == 0x2E ||
    c == 0x5B ||
    c == 0x5D ||
    c == 0x25;

bool _endsParamValue(int c) =>
    _isWs(c) ||
    c == 0x26 || // &
    c == 0x23 || // #
    c == 0x3B || // ;
    c == 0x22 ||
    c == 0x27 ||
    c == 0x60 ||
    c == 0x3C ||
    c == 0x3E ||
    c == 0x5C;

bool _isJsonNameChar(int c) =>
    _isAlnum(c) || c == 0x5F || c == 0x2D || c == 0x2E || c == 0x24;

bool _endsLiteral(int c) =>
    _isWs(c) ||
    c == 0x2C ||
    c == 0x7D ||
    c == 0x5D ||
    c == 0x22 ||
    c == 0x27 ||
    c == 0x5C;

bool _isB64Url(int c) => _isAlnum(c) || c == 0x2D || c == 0x5F;

bool _isToken68(int c) =>
    _isAlnum(c) ||
    c == 0x2D ||
    c == 0x2E ||
    c == 0x5F ||
    c == 0x7E ||
    c == 0x2B ||
    c == 0x2F;

bool _isCookieNameChar(int c) =>
    _isAlnum(c) || '!#\$%&\'*+-.^_`|~'.codeUnits.contains(c);

bool _startsWithCI(String t, int i, String lowerWord) {
  if (i + lowerWord.length > t.length) return false;
  for (var k = 0; k < lowerWord.length; k++) {
    if (_lower(t.codeUnitAt(i + k)) != lowerWord.codeUnitAt(k)) return false;
  }
  return true;
}

String _lowerAscii(String s) =>
    String.fromCharCodes([for (final c in s.codeUnits) _lower(c)]);

/// Where a quoted value starting at [from] ends (exclusive): at the next
/// [quote] not escaped by a backslash, or for a `\"`-escaped value (JSON
/// inside a JSON string) at its closing `\"`; at a line end when
/// [stopAtEol]; else at the end of [t].
int _quoteEnd(
  String t,
  int from,
  int quote,
  RedactionWork w, {
  bool escaped = false,
  bool stopAtEol = false,
}) {
  var run = 0;
  for (var j = from; j < t.length; j++) {
    w.spend();
    final c = t.codeUnitAt(j);
    if (c == 0x5C) {
      run++;
      continue;
    }
    if (c == quote) {
      if (!escaped && run.isEven) return j;
      if (escaped && run % 4 == 1) return j - 1;
    }
    if (stopAtEol && _isEol(c)) return j;
    run = 0;
  }
  return t.length;
}

// ---------------------------------------------------------------------------
// Pattern rules. Each adds (start, end) ranges to `spans`; each is a single
// left-to-right scan that never revisits a character more than a bounded
// number of times.

void _rules(String t, List<int> spans, RedactionWork w) {
  _headerLines(t, spans, w);
  _jsonKeys(t, spans, w);
  _params(t, spans, w);
  _userinfo(t, spans, w);
  _curl(t, spans, w);
  _bearer(t, spans, w);
  _jwt(t, spans, w);
}

/// `Authorization: …`, `Proxy-Authorization: …`, `Cookie: …` and
/// `Set-Cookie: …` in header-like text.
void _headerLines(String t, List<int> spans, RedactionWork w) {
  for (var i = 0; i < t.length; i++) {
    w.spend();
    final c = _lower(t.codeUnitAt(i));
    if (c != 0x61 && c != 0x63 && c != 0x70 && c != 0x73) continue;
    if (i > 0 && _isHeaderNameChar(t.codeUnitAt(i - 1))) continue;
    _HeaderKind? kind;
    var k = i;
    for (final (name, nameKind) in _headerNames) {
      if (_startsWithCI(t, i, name)) {
        kind = nameKind;
        k = i + name.length;
        break;
      }
    }
    if (kind == null) continue;
    if (k < t.length && _isHeaderNameChar(t.codeUnitAt(k))) continue;
    // `"Name": …` is JSON-like text, handled by _jsonKeys.
    if (k < t.length) {
      final next = t.codeUnitAt(k);
      if (next == 0x22 || next == 0x27 || next == 0x5C) continue;
    }
    while (k < t.length && _isSpace(t.codeUnitAt(k))) {
      k++;
    }
    if (k >= t.length || t.codeUnitAt(k) != 0x3A) continue;
    k++;
    while (k < t.length && _isSpace(t.codeUnitAt(k))) {
      k++;
    }
    final before = i > 0 ? t.codeUnitAt(i - 1) : 0;
    int end;
    if (before == 0x22 || before == 0x27) {
      // `-H "Authorization: …"`: the value ends with the enclosing quote.
      final escaped = before == 0x22 && i > 1 && t.codeUnitAt(i - 2) == 0x5C;
      end = _quoteEnd(t, k, before, w, escaped: escaped, stopAtEol: true);
    } else {
      end = k;
      while (end < t.length && !_isEol(t.codeUnitAt(end))) {
        w.spend();
        end++;
      }
    }
    _headerValue(kind, t, k, end, spans, w);
    if (end > i) i = end - 1;
  }
}

/// `"name": value` in JSON-like text (also `'name'` and `\"name\"`).
void _jsonKeys(String t, List<int> spans, RedactionWork w) {
  var i = 0;
  while (i < t.length) {
    w.spend();
    final q = t.codeUnitAt(i);
    if (q != 0x22 && q != 0x27) {
      i++;
      continue;
    }
    final escaped = q == 0x22 && i > 0 && t.codeUnitAt(i - 1) == 0x5C;
    var j = i + 1;
    while (j < t.length &&
        j - i <= redactionJsonNameScanChars &&
        _isJsonNameChar(t.codeUnitAt(j))) {
      w.spend();
      j++;
    }
    if (j == i + 1 || j >= t.length) {
      i++;
      continue;
    }
    var k = j;
    if (escaped) {
      if (t.codeUnitAt(k) != 0x5C ||
          k + 1 >= t.length ||
          t.codeUnitAt(k + 1) != 0x22) {
        i = j;
        continue;
      }
      k += 2;
    } else {
      if (t.codeUnitAt(k) != q) {
        i = j;
        continue;
      }
      k++;
    }
    while (k < t.length && _isWs(t.codeUnitAt(k))) {
      w.spend();
      k++;
    }
    if (k >= t.length || t.codeUnitAt(k) != 0x3A) {
      i = j;
      continue;
    }
    k++;
    while (k < t.length && _isWs(t.codeUnitAt(k))) {
      w.spend();
      k++;
    }
    final name = t.substring(i + 1, j);
    final kind = _headerKindOf(name);
    if (kind == null && !isSensitiveName(name, json: true)) {
      i = j;
      continue;
    }
    if (k >= t.length) break;
    final v = t.codeUnitAt(k);
    final escapedValue =
        v == 0x5C && k + 1 < t.length && t.codeUnitAt(k + 1) == 0x22;
    if (v == 0x22 || v == 0x27 || escapedValue) {
      final start = k + (escapedValue ? 2 : 1);
      final end = _quoteEnd(
        t,
        start,
        escapedValue ? 0x22 : v,
        w,
        escaped: escapedValue,
      );
      if (kind != null) {
        _headerValue(kind, t, start, end, spans, w);
      } else if (end > start) {
        spans.addAll([start, end]);
      }
      i = end + 1;
    } else if (v == 0x7B || v == 0x5B) {
      final end = _balancedEnd(t, k, w);
      spans.addAll([k, end]);
      i = end;
    } else {
      var end = k;
      while (end < t.length && !_endsLiteral(t.codeUnitAt(end))) {
        w.spend();
        end++;
      }
      final literal = t.substring(k, end);
      if (end > k &&
          literal != 'true' &&
          literal != 'false' &&
          literal != 'null') {
        spans.addAll([k, end]);
      }
      i = end > j ? end : j;
    }
  }
}

/// The end (exclusive) of the JSON object or array starting at [from], or
/// the end of [t] when it does not close.
int _balancedEnd(String t, int from, RedactionWork w) {
  var depth = 0;
  var j = from;
  while (j < t.length) {
    w.spend();
    final c = t.codeUnitAt(j);
    if (c == 0x22 || c == 0x27) {
      j = _quoteEnd(t, j + 1, c, w) + 1;
      continue;
    }
    if (c == 0x7B || c == 0x5B) {
      depth++;
    } else if (c == 0x7D || c == 0x5D) {
      depth--;
      if (depth == 0) return j + 1;
    }
    j++;
  }
  return t.length;
}

/// `name=value` with a sensitive name: queries, fragments, form bodies.
void _params(String t, List<int> spans, RedactionWork w) {
  var i = 0;
  while (i < t.length) {
    w.spend();
    if (t.codeUnitAt(i) != 0x3D) {
      i++;
      continue;
    }
    var s = i;
    while (s > 0 &&
        i - s < redactionParamNameScanChars &&
        _isParamNameChar(t.codeUnitAt(s - 1))) {
      w.spend();
      s--;
    }
    if (s == i || !isSensitiveName(_percentDecode(t, s, i), json: false)) {
      i++;
      continue;
    }
    var e = i + 1;
    while (e < t.length && !_endsParamValue(t.codeUnitAt(e))) {
      w.spend();
      e++;
    }
    if (e > i + 1) spans.addAll([i + 1, e]);
    i = e > i ? e : i + 1;
  }
}

/// [t] from [start] to [end] with `%XX` escapes decoded to ASCII.
String _percentDecode(String t, int start, int end) {
  final out = StringBuffer();
  for (var i = start; i < end; i++) {
    final c = t.codeUnitAt(i);
    if (c == 0x25 && i + 2 < end) {
      final hi = _hexDigit(t.codeUnitAt(i + 1));
      final lo = _hexDigit(t.codeUnitAt(i + 2));
      if (hi >= 0 && lo >= 0) {
        out.writeCharCode((hi << 4) | lo);
        i += 2;
        continue;
      }
    }
    out.writeCharCode(c);
  }
  return out.toString();
}

int _hexDigit(int c) {
  if (c >= 0x30 && c <= 0x39) return c - 0x30;
  final l = _lower(c);
  if (l >= 0x61 && l <= 0x66) return l - 0x61 + 10;
  return -1;
}

/// `scheme://userinfo@host`: hides the whole userinfo (a token is often the
/// user name, as in `https://TOKEN@host`).
void _userinfo(String t, List<int> spans, RedactionWork w) {
  var from = 0;
  while (true) {
    final idx = t.indexOf('://', from);
    if (idx < 0) return;
    final a = idx + 3;
    var e = a;
    var at = -1;
    while (e < t.length && e - a < redactionUserinfoScanChars) {
      w.spend();
      final c = t.codeUnitAt(e);
      if (c == 0x2F ||
          c == 0x3F ||
          c == 0x23 ||
          _isWs(c) ||
          c == 0x22 ||
          c == 0x27 ||
          c == 0x3C ||
          c == 0x3E ||
          c == 0x5C ||
          c == 0x60) {
        break;
      }
      if (c == 0x40) at = e;
      e++;
    }
    if (at > a) spans.addAll([a, at]);
    from = e > a ? e : a;
  }
}

const List<String> _curlCredentialFlags = [
  '--proxy-user',
  '--oauth2-bearer',
  '--user',
  '-u',
  '-U',
];
const List<String> _curlCookieFlags = ['--cookie', '-b'];

/// curl credential and cookie arguments.
void _curl(String t, List<int> spans, RedactionWork w) {
  for (var i = 0; i < t.length; i++) {
    w.spend();
    if (t.codeUnitAt(i) != 0x2D) continue;
    if (i > 0 && !_isWs(t.codeUnitAt(i - 1))) continue;
    String? flag;
    var cookie = false;
    for (final f in _curlCredentialFlags) {
      if (t.startsWith(f, i)) {
        flag = f;
        break;
      }
    }
    if (flag == null) {
      for (final f in _curlCookieFlags) {
        if (t.startsWith(f, i)) {
          flag = f;
          cookie = true;
          break;
        }
      }
    }
    if (flag == null) continue;
    var k = i + flag.length;
    if (k >= t.length) continue;
    final sep = t.codeUnitAt(k);
    if (!(_isSpace(sep) || (flag.startsWith('--') && sep == 0x3D))) continue;
    k++;
    while (k < t.length && _isSpace(t.codeUnitAt(k))) {
      k++;
    }
    if (k >= t.length) continue;
    final q = t.codeUnitAt(k);
    int start;
    int end;
    if (q == 0x22 || q == 0x27) {
      start = k + 1;
      end = _quoteEnd(t, start, q, w, stopAtEol: true);
    } else {
      start = k;
      end = k;
      while (end < t.length && !_isWs(t.codeUnitAt(end))) {
        w.spend();
        end++;
      }
    }
    if (cookie) {
      _headerValue(_HeaderKind.cookie, t, start, end, spans, w);
    } else if (end > start) {
      spans.addAll([start, end]);
    }
    if (end > i) i = end - 1;
  }
}

/// `Bearer <token>` anywhere (a heuristic beyond the spec: at least 6
/// token68 characters).
void _bearer(String t, List<int> spans, RedactionWork w) {
  for (var i = 0; i < t.length; i++) {
    w.spend();
    if (_lower(t.codeUnitAt(i)) != 0x62) continue;
    if (i > 0 && _isAlnum(t.codeUnitAt(i - 1))) continue;
    if (!_startsWithCI(t, i, 'bearer')) continue;
    var k = i + 6;
    if (k >= t.length || !_isSpace(t.codeUnitAt(k))) continue;
    while (k < t.length && _isSpace(t.codeUnitAt(k))) {
      k++;
    }
    final start = k;
    while (k < t.length && _isToken68(t.codeUnitAt(k))) {
      w.spend();
      k++;
    }
    while (k < t.length && t.codeUnitAt(k) == 0x3D) {
      k++;
    }
    if (k - start >= 6) spans.addAll([start, k]);
    if (k > i) i = k - 1;
  }
}

/// JWTs: three base64url segments joined by dots, the first two starting
/// `eyJ` (a heuristic beyond the spec).
void _jwt(String t, List<int> spans, RedactionWork w) {
  var i = 0;
  while (i + 3 <= t.length) {
    w.spend();
    if (!t.startsWith('eyJ', i) || (i > 0 && _isB64Url(t.codeUnitAt(i - 1)))) {
      i++;
      continue;
    }
    var a = i;
    while (a < t.length && _isB64Url(t.codeUnitAt(a))) {
      w.spend();
      a++;
    }
    if (a - i < 4 ||
        a >= t.length ||
        t.codeUnitAt(a) != 0x2E ||
        !t.startsWith('eyJ', a + 1)) {
      i = a > i ? a : i + 1;
      continue;
    }
    var b = a + 1;
    while (b < t.length && _isB64Url(t.codeUnitAt(b))) {
      w.spend();
      b++;
    }
    if (b >= t.length || t.codeUnitAt(b) != 0x2E) {
      i = b;
      continue;
    }
    var c = b + 1;
    while (c < t.length && _isB64Url(t.codeUnitAt(c))) {
      w.spend();
      c++;
    }
    spans.addAll([i, c]);
    i = c;
  }
}

// ---------------------------------------------------------------------------
// Header values.

/// Hides the secret parts of a header value at [start, end) of [t].
void _headerValue(
  _HeaderKind kind,
  String t,
  int start,
  int end,
  List<int> spans,
  RedactionWork w,
) {
  switch (kind) {
    case _HeaderKind.auth:
      _authValue(t, start, end, spans, w);
    case _HeaderKind.cookie:
    case _HeaderKind.setCookie:
      var p = start;
      var first = true;
      while (p < end) {
        var q = p;
        while (q < end && t.codeUnitAt(q) != 0x3B) {
          w.spend();
          q++;
        }
        _cookiePart(kind == _HeaderKind.cookie || first, t, p, q, spans);
        first = false;
        p = q + 1;
      }
  }
}

/// `Scheme credentials`: keeps a known scheme word, hides the rest; hides
/// everything when there is no known scheme.
void _authValue(
  String t,
  int start,
  int end,
  List<int> spans,
  RedactionWork w,
) {
  var s = start;
  var e = end;
  while (s < e && _isWs(t.codeUnitAt(s))) {
    s++;
  }
  while (e > s && _isWs(t.codeUnitAt(e - 1))) {
    e--;
  }
  if (s >= e) return;
  var wordEnd = s;
  while (wordEnd < e &&
      (_isAlnum(t.codeUnitAt(wordEnd)) || t.codeUnitAt(wordEnd) == 0x2D)) {
    w.spend();
    wordEnd++;
  }
  if (wordEnd < e &&
      _isSpace(t.codeUnitAt(wordEnd)) &&
      _authSchemes.contains(_lowerAscii(t.substring(s, wordEnd)))) {
    var r = wordEnd;
    while (r < e && _isSpace(t.codeUnitAt(r))) {
      r++;
    }
    if (r < e) spans.addAll([r, e]);
  } else {
    spans.addAll([s, e]);
  }
}

/// One `;`-separated part of a cookie header. A cookie ([isCookie], also
/// the first part of `Set-Cookie`) keeps its name and hides its value; a
/// `Set-Cookie` attribute is kept only when well-formed and known.
void _cookiePart(bool isCookie, String t, int start, int end, List<int> spans) {
  var a = start;
  var b = end;
  while (a < b && _isSpace(t.codeUnitAt(a))) {
    a++;
  }
  while (b > a && _isSpace(t.codeUnitAt(b - 1))) {
    b--;
  }
  if (a >= b) return;
  var eq = -1;
  for (var k = a; k < b; k++) {
    if (t.codeUnitAt(k) == 0x3D) {
      eq = k;
      break;
    }
  }
  var nameEnd = eq < 0 ? b : eq;
  while (nameEnd > a && _isSpace(t.codeUnitAt(nameEnd - 1))) {
    nameEnd--;
  }
  var validName = nameEnd > a && nameEnd - a <= redactionCookieNameMaxChars;
  for (var k = a; validName && k < nameEnd; k++) {
    if (!_isCookieNameChar(t.codeUnitAt(k))) validName = false;
  }
  if (!validName || (isCookie && eq < 0)) {
    spans.addAll([a, b]);
    return;
  }
  var vs = eq < 0 ? b : eq + 1;
  while (vs < b && _isSpace(t.codeUnitAt(vs))) {
    vs++;
  }
  if (isCookie) {
    if (vs < b) spans.addAll([vs, b]);
    return;
  }
  final attr = _lowerAscii(t.substring(a, nameEnd));
  if (eq < 0) {
    if (!_cookieAttributes.contains(attr)) spans.addAll([a, b]);
    return;
  }
  if (vs < b && !_attributeValueOk(attr, t.substring(vs, b))) {
    spans.addAll([vs, b]);
  }
}

const Set<String> _cookieAttributes = {
  'domain',
  'expires',
  'httponly',
  'max-age',
  'partitioned',
  'path',
  'priority',
  'samesite',
  'secure',
};

bool _attributeValueOk(String attr, String v) {
  bool all(bool Function(int c) ok) => v.codeUnits.every(ok);
  switch (attr) {
    case 'expires':
      return v.length <= redactionCookieExpiresMaxChars &&
          _lowerAscii(v).endsWith('gmt') &&
          all(
            (c) =>
                _isAlnum(c) || c == 0x20 || c == 0x2C || c == 0x3A || c == 0x2D,
          );
    case 'max-age':
      final digits = v.startsWith('-') ? v.substring(1) : v;
      return digits.isNotEmpty &&
          digits.length <= redactionCookieMaxAgeMaxDigits &&
          digits.codeUnits.every((c) => c >= 0x30 && c <= 0x39);
    case 'domain':
      return v.length <= redactionCookieDomainMaxChars &&
          all((c) => _isAlnum(c) || c == 0x2E || c == 0x2D);
    case 'path':
      return v.startsWith('/') &&
          v.length <= redactionCookiePathMaxChars &&
          all(
            (c) =>
                c >= 0x21 &&
                c <= 0x7E &&
                c != 0x2C &&
                c != 0x3B &&
                c != 0x22 &&
                c != 0x5C &&
                c != 0x3D,
          );
    case 'samesite':
      return const {'strict', 'lax', 'none'}.contains(_lowerAscii(v));
    case 'priority':
      return const {'low', 'medium', 'high'}.contains(_lowerAscii(v));
    default:
      return false;
  }
}
