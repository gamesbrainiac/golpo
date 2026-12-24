/// The per-plugin set of known secret values that log redaction hides
/// wherever they appear (plugin-sandbox spec, "Secret redaction in logs").
///
/// The host services that handle a plugin's secrets feed the registry; the
/// log redactor (`SecretRedactor`) asks it for a compiled [SecretMatcher].
/// Values are held in memory only, never persisted, never logged and never
/// exposed by `toString`.
library;

import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import '../policy.dart';

/// What every redacted value is replaced by (plugin-sandbox spec).
const String redactionMarker = '[redacted]';

/// The secrets log redaction must hide, per plugin.
///
/// What the host must call (group 3 and later tasks; all on the main
/// isolate, which is where the log store runs):
///
/// * secure storage (`host.secureStorage`): [add] every value a plugin
///   writes, and every value it reads, before the value is returned to the
///   plugin. When the runtime starts a plugin, [add] the values it already
///   has in secure storage, so a value the plugin cached elsewhere (for
///   example in key-value storage) and logs before reading it again is still
///   hidden. On delete or overwrite do NOT [remove] the old value: entries
///   still in flight, and the plugin's own memory, may hold it.
/// * fetch (`host.fetch`): [add] the value of every cookie the host attaches
///   from or stores into the plugin's jar, and every `Authorization` /
///   `Proxy-Authorization` credential the plugin sends (header names are
///   also caught by the pattern rules, but the bare credential may be logged
///   on its own).
/// * sign-in (`host.auth`): [add] each captured cookie value and every
///   token-like value of the callback URL (query and fragment parameters).
/// * content keys (`getDownload` descriptors): [add] the `key` string as
///   delivered and [addBytes] its decoded bytes, so the hex and base64 forms
///   are hidden too.
/// * plugin removal: [clearPlugin].
///
/// Values shorter than `minRedactedSecretChars` (after trimming), longer
/// than `maxRedactedSecretChars`, or contained in [redactionMarker] are not
/// matched by value. A value that is JSON text also registers its string
/// leaves, so a token stored inside a JSON blob is hidden when logged alone.
abstract interface class SecretRegistry {
  /// Registers [value] as a secret of [pluginId]. Re-adding refreshes it.
  void add(String pluginId, String value);

  /// Registers raw key bytes (a content key) of [pluginId]: their lower and
  /// upper case hex and their base64 and base64url forms.
  void addBytes(String pluginId, List<int> bytes);

  /// Forgets a value registered with [add].
  void remove(String pluginId, String value);

  /// Forgets bytes registered with [addBytes].
  void removeBytes(String pluginId, List<int> bytes);

  /// Forgets every secret of [pluginId].
  void clearPlugin(String pluginId);

  /// The compiled matcher for [pluginId]'s current secrets. Never another
  /// plugin's: a plugin's secrets never apply to another plugin's entries.
  SecretMatcher matcherFor(String pluginId);
}

/// The in-memory [SecretRegistry]: bounded to `maxRedactedSecretsPerPlugin`
/// registrations per plugin (adding another forgets the oldest), with one
/// compiled matcher cached per plugin until its secrets change.
final class InMemorySecretRegistry implements SecretRegistry {
  final Map<String, LinkedHashMap<String, List<String>>> _byPlugin = {};
  final Map<String, SecretMatcher> _compiled = {};

  @override
  void add(String pluginId, String value) {
    final text = normaliseUtf16(value);
    final forms = <String>[];
    if (secretEligible(text)) forms.add(text);
    final trimmed = text.trim();
    if (trimmed != text && secretEligible(trimmed)) forms.add(trimmed);
    forms.addAll(_jsonLeaves(text));
    // A plugin can hex-encode its own key before logging it, so the hex of the
    // value's UTF-8 bytes is hidden too, in both letter cases.
    if (secretEligible(text)) {
      final bytes = utf8.encode(text);
      for (final upper in const [false, true]) {
        final hex = _hex(bytes, upper: upper);
        if (secretEligible(hex)) forms.add(hex);
      }
    }
    _put(pluginId, 's\u0000$text', forms);
  }

  @override
  void addBytes(String pluginId, List<int> bytes) {
    final forms = _byteForms(bytes);
    _put(pluginId, 'b\u0000${_hex(bytes, upper: false)}', forms);
  }

  @override
  void remove(String pluginId, String value) =>
      _drop(pluginId, 's\u0000${normaliseUtf16(value)}');

  @override
  void removeBytes(String pluginId, List<int> bytes) =>
      _drop(pluginId, 'b\u0000${_hex(bytes, upper: false)}');

  @override
  void clearPlugin(String pluginId) {
    _byPlugin.remove(pluginId);
    _compiled.remove(pluginId);
  }

  @override
  SecretMatcher matcherFor(String pluginId) {
    final cached = _compiled[pluginId];
    if (cached != null) return cached;
    final regs = _byPlugin[pluginId];
    final matcher = regs == null || regs.isEmpty
        ? SecretMatcher.empty
        : SecretMatcher([for (final forms in regs.values) ...forms]);
    _compiled[pluginId] = matcher;
    return matcher;
  }

  void _put(String pluginId, String key, List<String> forms) {
    if (forms.isEmpty) return;
    final regs = _byPlugin.putIfAbsent(pluginId, LinkedHashMap.new);
    regs.remove(key);
    regs[key] = List.unmodifiable(forms);
    while (regs.length > maxRedactedSecretsPerPlugin) {
      regs.remove(regs.keys.first);
    }
    _compiled.remove(pluginId);
  }

  void _drop(String pluginId, String key) {
    final regs = _byPlugin[pluginId];
    if (regs == null || regs.remove(key) == null) return;
    if (regs.isEmpty) _byPlugin.remove(pluginId);
    _compiled.remove(pluginId);
  }

  /// Never shows a secret.
  @override
  String toString() => 'InMemorySecretRegistry(${_byPlugin.length} plugins)';
}

/// Whether [value] is matched by value: long enough after trimming, not too
/// long, and not part of [redactionMarker] (which would make every marker
/// contain the secret).
bool secretEligible(String value) =>
    value.trim().length >= minRedactedSecretChars &&
    value.length <= maxRedactedSecretChars &&
    !redactionMarker.contains(value);

/// The eligible string leaves of [text] when it is a JSON object or array.
List<String> _jsonLeaves(String text) {
  final t = text.trimLeft();
  if (t.isEmpty || (t[0] != '{' && t[0] != '[')) return const [];
  if (text.length > redactionJsonSecretFactor * maxRedactedSecretChars) {
    return const [];
  }
  Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on Object {
    return const [];
  }
  final out = <String>[];
  void walk(Object? v, int depth) {
    if (out.length >= redactionMaxJsonLeaves ||
        depth > redactionMaxJsonLeafDepth) {
      return;
    }
    switch (v) {
      case final String s:
        final n = normaliseUtf16(s);
        if (secretEligible(n) && n != text) out.add(n);
      case final List<Object?> l:
        for (final e in l) {
          walk(e, depth + 1);
        }
      case final Map<String, Object?> m:
        for (final e in m.values) {
          walk(e, depth + 1);
        }
    }
  }

  walk(decoded, 0);
  return out;
}

List<String> _byteForms(List<int> bytes) {
  if (bytes.isEmpty) return const [];
  final b = Uint8List.fromList([for (final x in bytes) x & 0xFF]);
  final std = base64.encode(b);
  return {
    _hex(b, upper: false),
    _hex(b, upper: true),
    std,
    std.replaceAll('+', '-').replaceAll('/', '_'),
  }.where(secretEligible).toList();
}

String _hex(List<int> bytes, {required bool upper}) {
  const lower = '0123456789abcdef';
  const upperDigits = '0123456789ABCDEF';
  final digits = upper ? upperDigits : lower;
  final out = StringBuffer();
  for (final x in bytes) {
    out
      ..write(digits[(x >> 4) & 0xF])
      ..write(digits[x & 0xF]);
  }
  return out.toString();
}

/// Replaces unpaired surrogates (invalid UTF-16) with U+FFFD, the same way
/// the log store does, so what is matched is exactly what is stored.
String normaliseUtf16(String text) {
  StringBuffer? out;
  for (var i = 0; i < text.length; i++) {
    final unit = text.codeUnitAt(i);
    var bad = false;
    if (unit >= 0xD800 && unit <= 0xDBFF) {
      if (i + 1 < text.length) {
        final next = text.codeUnitAt(i + 1);
        if (next >= 0xDC00 && next <= 0xDFFF) {
          out?.writeCharCode(unit);
          out?.writeCharCode(next);
          i++;
          continue;
        }
      }
      bad = true;
    } else if (unit >= 0xDC00 && unit <= 0xDFFF) {
      bad = true;
    }
    if (bad && out == null) out = StringBuffer(text.substring(0, i));
    if (bad) {
      out!.writeCharCode(0xFFFD);
    } else {
      out?.writeCharCode(unit);
    }
  }
  return out?.toString() ?? text;
}

/// Thrown when redaction exceeds its work budget; the redactor then
/// replaces the string with [redactionMarker].
final class RedactionBudgetExceeded implements Exception {
  const RedactionBudgetExceeded();
}

/// Counts the work one redaction of one string may spend.
final class RedactionWork {
  RedactionWork(this.limit);

  /// Most units that may be spent.
  final int limit;

  /// Units spent so far.
  int used = 0;

  /// Spends [n] units; throws [RedactionBudgetExceeded] beyond [limit].
  void spend([int n = 1]) {
    used += n;
    if (used > limit) throw const RedactionBudgetExceeded();
  }
}

/// A compiled multi-pattern matcher over one plugin's secrets.
///
/// Each secret is expanded into byte patterns: its UTF-8 bytes; with spaces
/// as `+` (form encoding); JSON-escaped (also with `\/`); and its standard
/// and URL-safe base64 at every byte alignment (unpadded, plus the cores a
/// secret leaves inside a longer base64 run). The patterns are matched with
/// one Aho-Corasick automaton (linear in the text) over three views of the
/// text: as is, with `%XX` escapes decoded (any hex case), and with JSON
/// string escapes decoded (`\"`, `\\`, `\/`, `\b\f\n\r\t`, `\uXXXX` and
/// surrogate pairs). A view symbol keeps the source range it came from, so
/// every match maps back to the exact characters to replace.
///
/// A text that ends with at least `minRedactedSecretChars` bytes of the
/// start of a pattern (before an optional trailing `…`, which the worker
/// appends when it cuts a message) has that tail matched as well, so a
/// secret cut by truncation does not leave its beginning behind.
final class SecretMatcher {
  /// Compiles [secrets] (already normalised and eligible).
  factory SecretMatcher(Iterable<String> secrets) {
    final patterns = <String, Uint8List>{};
    for (final s in secrets) {
      for (final p in _patternsOf(s)) {
        if (p.length < minRedactedSecretChars) continue;
        final key = latin1.decode(p);
        // A pattern inside the marker would match every marker.
        if (redactionMarker.contains(key)) continue;
        patterns[key] = p;
      }
    }
    if (patterns.isEmpty) return empty;
    return SecretMatcher._build(patterns.values.toList());
  }

  SecretMatcher._(this._goto, this._fail, this._out, this._depth, this._count);

  factory SecretMatcher._build(List<Uint8List> patterns) {
    final goto = <int, int>{};
    final depth = <int>[0];
    final out = <int>[0];
    final children = <List<int>>[<int>[]];
    for (final p in patterns) {
      var node = 0;
      for (final b in p) {
        final key = (node << 8) | b;
        var next = goto[key];
        if (next == null) {
          next = depth.length;
          goto[key] = next;
          depth.add(depth[node] + 1);
          out.add(0);
          children.add(<int>[]);
          children[node].add(b);
        }
        node = next;
      }
      if (p.length > out[node]) out[node] = p.length;
    }
    final fail = List<int>.filled(depth.length, 0);
    final queue = Queue<int>()..add(0);
    while (queue.isNotEmpty) {
      final u = queue.removeFirst();
      for (final b in children[u]) {
        final v = goto[(u << 8) | b]!;
        if (u != 0) {
          var f = fail[u];
          while (f != 0 && !goto.containsKey((f << 8) | b)) {
            f = fail[f];
          }
          fail[v] = goto[(f << 8) | b] ?? 0;
        }
        if (out[fail[v]] > out[v]) out[v] = out[fail[v]];
        queue.add(v);
      }
    }
    return SecretMatcher._(goto, fail, out, depth, patterns.length);
  }

  /// A matcher with no secrets.
  static final SecretMatcher empty = SecretMatcher._(
    const {},
    const [0],
    const [0],
    const [0],
    0,
  );

  final Map<int, int> _goto;
  final List<int> _fail;

  /// The length of the longest pattern ending at each node.
  final List<int> _out;
  final List<int> _depth;
  final int _count;

  /// Whether there is nothing to match.
  bool get isEmpty => _count == 0;

  /// Adds to [spans] (as start, end pairs of UTF-16 indices into [text]) the
  /// range of every pattern occurrence in any view of [text].
  void collect(String text, List<int> spans, RedactionWork work) {
    if (isEmpty || text.isEmpty) return;
    final ellipsisAt = text.codeUnitAt(text.length - 1) == 0x2026
        ? text.length - 1
        : -1;
    _scan(_View.raw(text, work), spans, ellipsisAt, work);
    if (text.contains('%')) {
      _scan(_View.percent(text, work), spans, ellipsisAt, work);
    }
    if (text.contains(r'\')) {
      _scan(_View.json(text, work), spans, ellipsisAt, work);
    }
  }

  /// Whether any pattern occurs in any view of [text] (the tail rule
  /// included).
  bool hasMatch(String text, RedactionWork work) {
    final spans = <int>[];
    collect(text, spans, work);
    return spans.isNotEmpty;
  }

  void _scan(_View v, List<int> spans, int ellipsisAt, RedactionWork work) {
    var state = 0;
    var beforeEllipsis = -1;
    var ellipsisSymbol = -1;
    for (var p = 0; p < v.length; p++) {
      if (v.starts[p] == ellipsisAt && ellipsisSymbol < 0) {
        beforeEllipsis = state;
        ellipsisSymbol = p;
      }
      final b = v.bytes[p];
      work.spend();
      var next = _goto[(state << 8) | b];
      while (next == null && state != 0) {
        work.spend();
        state = _fail[state];
        next = _goto[(state << 8) | b];
      }
      state = next ?? 0;
      final len = _out[state];
      if (len > 0) spans.addAll([v.starts[p - len + 1], v.ends[p]]);
    }
    void tail(int s, int endSymbol) {
      final d = _depth[s];
      if (d >= minRedactedSecretChars && endSymbol > 0) {
        spans.addAll([v.starts[endSymbol - d], v.ends[endSymbol - 1]]);
      }
    }

    tail(state, v.length);
    if (ellipsisSymbol >= 0) tail(beforeEllipsis, ellipsisSymbol);
  }

  /// Never shows a secret.
  @override
  String toString() => 'SecretMatcher($_count patterns)';
}

/// The byte patterns one secret is matched by.
List<Uint8List> _patternsOf(String secret) {
  final out = <Uint8List>[];
  final raw = Uint8List.fromList(utf8.encode(secret));
  out.add(raw);
  if (secret.contains(' ')) {
    out.add(Uint8List.fromList(utf8.encode(secret.replaceAll(' ', '+'))));
  }
  final json = jsonEncode(secret);
  final inner = json.substring(1, json.length - 1);
  if (inner != secret) out.add(Uint8List.fromList(utf8.encode(inner)));
  if (inner.contains('/')) {
    out.add(Uint8List.fromList(utf8.encode(inner.replaceAll('/', r'\/'))));
  }
  for (final b64 in _base64Forms(raw)) {
    out.add(Uint8List.fromList(ascii.encode(b64)));
    out.add(
      Uint8List.fromList(
        ascii.encode(b64.replaceAll('+', '-').replaceAll('/', '_')),
      ),
    );
  }
  return out;
}

/// The standard base64 strings that encode [bytes]: the whole encoding with
/// and without padding, and for each byte alignment 0, 1 and 2 inside a
/// longer run, the characters determined by [bytes] alone.
List<String> _base64Forms(Uint8List bytes) {
  final whole = base64.encode(bytes);
  final forms = <String>[whole, whole.replaceAll('=', '')];
  for (var k = 0; k < 3; k++) {
    final shifted = Uint8List(k + bytes.length)
      ..setRange(k, k + bytes.length, bytes);
    final enc = base64.encode(shifted);
    final start = (8 * k + 5) ~/ 6;
    final end = (8 * (k + bytes.length)) ~/ 6;
    if (end > start) forms.add(enc.substring(start, end));
  }
  return forms;
}

/// A byte view of a text: each byte with the UTF-16 range it came from.
final class _View {
  _View._(int capacity)
    : bytes = Uint8List(capacity),
      starts = Int32List(capacity),
      ends = Int32List(capacity);

  final Uint8List bytes;
  final Int32List starts;
  final Int32List ends;
  int length = 0;

  void _add(int byte, int start, int end) {
    bytes[length] = byte;
    starts[length] = start;
    ends[length] = end;
    length++;
  }

  /// Adds the UTF-8 bytes of [codePoint], all mapped to [start, end).
  void _addCodePoint(int codePoint, int start, int end) {
    if (codePoint < 0x80) {
      _add(codePoint, start, end);
    } else if (codePoint < 0x800) {
      _add(0xC0 | (codePoint >> 6), start, end);
      _add(0x80 | (codePoint & 0x3F), start, end);
    } else if (codePoint < 0x10000) {
      _add(0xE0 | (codePoint >> 12), start, end);
      _add(0x80 | ((codePoint >> 6) & 0x3F), start, end);
      _add(0x80 | (codePoint & 0x3F), start, end);
    } else {
      _add(0xF0 | (codePoint >> 18), start, end);
      _add(0x80 | ((codePoint >> 12) & 0x3F), start, end);
      _add(0x80 | ((codePoint >> 6) & 0x3F), start, end);
      _add(0x80 | (codePoint & 0x3F), start, end);
    }
  }

  /// Adds the code point at [i] of [text] as is; returns the next index.
  int _addRaw(String text, int i) {
    final unit = text.codeUnitAt(i);
    if (unit >= 0xD800 && unit <= 0xDBFF && i + 1 < text.length) {
      final next = text.codeUnitAt(i + 1);
      if (next >= 0xDC00 && next <= 0xDFFF) {
        _addCodePoint(
          0x10000 + ((unit - 0xD800) << 10) + (next - 0xDC00),
          i,
          i + 2,
        );
        return i + 2;
      }
    }
    _addCodePoint(_isSurrogate(unit) ? 0xFFFD : unit, i, i + 1);
    return i + 1;
  }

  factory _View.raw(String text, RedactionWork work) {
    final v = _View._(text.length * 3);
    for (var i = 0; i < text.length;) {
      work.spend();
      i = v._addRaw(text, i);
    }
    return v;
  }

  factory _View.percent(String text, RedactionWork work) {
    final v = _View._(text.length * 3);
    for (var i = 0; i < text.length;) {
      work.spend();
      if (text.codeUnitAt(i) == 0x25 && i + 2 < text.length) {
        final hi = _hexValue(text.codeUnitAt(i + 1));
        final lo = _hexValue(text.codeUnitAt(i + 2));
        if (hi >= 0 && lo >= 0) {
          v._add((hi << 4) | lo, i, i + 3);
          i += 3;
          continue;
        }
      }
      i = v._addRaw(text, i);
    }
    return v;
  }

  factory _View.json(String text, RedactionWork work) {
    final v = _View._(text.length * 3);
    for (var i = 0; i < text.length;) {
      work.spend();
      if (text.codeUnitAt(i) == 0x5C && i + 1 < text.length) {
        final c = text.codeUnitAt(i + 1);
        final simple = switch (c) {
          0x22 => 0x22,
          0x5C => 0x5C,
          0x2F => 0x2F,
          0x62 => 0x08,
          0x66 => 0x0C,
          0x6E => 0x0A,
          0x72 => 0x0D,
          0x74 => 0x09,
          _ => -1,
        };
        if (simple >= 0) {
          v._add(simple, i, i + 2);
          i += 2;
          continue;
        }
        final unit = c == 0x75 ? _hex4(text, i + 2) : -1;
        if (unit >= 0) {
          if (unit >= 0xD800 && unit <= 0xDBFF) {
            final low =
                i + 7 < text.length &&
                    text.codeUnitAt(i + 6) == 0x5C &&
                    text.codeUnitAt(i + 7) == 0x75
                ? _hex4(text, i + 8)
                : -1;
            if (low >= 0xDC00 && low <= 0xDFFF) {
              v._addCodePoint(
                0x10000 + ((unit - 0xD800) << 10) + (low - 0xDC00),
                i,
                i + 12,
              );
              i += 12;
              continue;
            }
          }
          v._addCodePoint(_isSurrogate(unit) ? 0xFFFD : unit, i, i + 6);
          i += 6;
          continue;
        }
      }
      i = v._addRaw(text, i);
    }
    return v;
  }
}

bool _isSurrogate(int unit) => unit >= 0xD800 && unit <= 0xDFFF;

int _hexValue(int c) {
  if (c >= 0x30 && c <= 0x39) return c - 0x30;
  if (c >= 0x41 && c <= 0x46) return c - 0x41 + 10;
  if (c >= 0x61 && c <= 0x66) return c - 0x61 + 10;
  return -1;
}

/// The value of the four hex digits at [i] of [text], or -1.
int _hex4(String text, int i) {
  if (i + 4 > text.length) return -1;
  var value = 0;
  for (var k = 0; k < 4; k++) {
    final d = _hexValue(text.codeUnitAt(i + k));
    if (d < 0) return -1;
    value = (value << 4) | d;
  }
  return value;
}
