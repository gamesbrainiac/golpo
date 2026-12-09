/// Host name normalisation for the plugin network allowlist (task 1.4).
///
/// [normalizeHostName] turns a host name into the one form every comparison
/// uses: lowercase ASCII, A-labels (`xn--...`) for internationalised labels,
/// no trailing dot. Anything it cannot handle with certainty is rejected
/// (null), never passed through.
///
/// ## IDNA: what is and is not implemented
///
/// Implemented (IDNA2008, RFC 5890-5892, plus the parts of UTS #46 that need
/// no data tables):
/// - Punycode (RFC 3492) in both directions; an `xn--` label must decode, must
///   contain a non-ASCII character, must pass the Unicode label rules below
///   and must re-encode to exactly itself (so there is one spelling per name).
/// - ASCII labels follow the LDH rule: `a-z`, `0-9` and `-`, no leading or
///   trailing hyphen, and no `--` in positions 3-4 unless the label is an
///   A-label (RFC 5891 4.2.3.1). ASCII is lowercased; one trailing dot is
///   removed; empty labels are rejected.
/// - Lengths: 63 octets per label (after encoding), 253 for the name.
/// - Unicode labels may contain only lowercase letters, other letters,
///   modifier letters, combining marks and decimal digits (general categories
///   Ll, Lo, Lm, Mn, Mc, Nd, read from the Unicode data the Dart runtime ships
///   for regular expressions) and must not start with a combining mark.
///   Within those categories, blocks whose characters UTS #46 maps to other
///   characters (fullwidth and halfwidth forms, mathematical alphanumerics,
///   letterlike symbols, compatibility ideographs and jamo, presentation forms,
///   spacing modifier letters, phonetic superscripts) are rejected, as are the
///   four IDNA deviation characters (U+00DF, U+03C2, U+200C, U+200D).
///
/// Not implemented, deliberately:
/// - The UTS #46 mapping step (case folding of non-ASCII, NFKC compatibility
///   mapping, dot-like separators such as U+3002) and NFC normalisation. Input
///   that would need mapping is rejected instead of mapped: uppercase or
///   titlecase non-ASCII letters and every character outside the allowed
///   categories fail. Input that is not in NFC (a decomposed `e` + U+0301) is
///   encoded as given, which produces a different A-label from the NFC
///   spelling.
/// - The IDNA2008 per-code-point derived property table (PVALID, CONTEXTJ,
///   CONTEXTO, DISALLOWED, UNASSIGNED), the Bidi rule (RFC 5893) and the
///   CONTEXTJ/CONTEXTO rules. The category filter above is a strict subset
///   approximation: the joiners (CONTEXTJ) and the CONTEXTO punctuation are
///   outside the allowed categories and so always rejected.
/// - Mixed-script and confusable detection (UTS #39); the design does not ask
///   for it.
///
/// Why this is safe here: the allowlist is the only thing that decides, and it
/// compares A-labels produced by this one function on both sides (the
/// manifest's patterns and the requested host). A name this function maps
/// differently from a browser can therefore only fail to match, never match
/// something else, provided callers connect to the normalised host they
/// checked (see `DomainAllowlist.checkedUri`) rather than re-parsing the
/// original text with another IDNA implementation. Names outside the
/// supported subset are rejected, so the gaps fail closed.
library;

import 'punycode.dart';

const _maxLabelLength = 63;
const _maxNameLength = 253;

/// Characters a host name may never contain in any form: they belong to other
/// URL parts (scheme, port, path, userinfo, query, fragment), are IPv6
/// brackets, escapes or whitespace.
final _structural = RegExp(r'[\s/\\:@?#%\[\]*]');

final _ldhLabel = RegExp(r'^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$');

final _allowedUnicode = RegExp(
  r'^[\p{Ll}\p{Lo}\p{Lm}\p{Mn}\p{Mc}\p{Nd}]+$',
  unicode: true,
);

final _startsWithMark = RegExp(r'^\p{M}', unicode: true);

/// Code point ranges inside the allowed categories that UTS #46 maps to other
/// characters, plus the IDNA deviation characters. Rejecting them keeps
/// lookalike spellings (fullwidth `ｅｘａｍｐｌｅ`, mathematical bold letters)
/// out of manifests and consent screens.
const _mappedRanges = <(int, int)>[
  (0x00AA, 0x00AA), // feminine ordinal indicator
  (0x00BA, 0x00BA), // masculine ordinal indicator
  (0x00DF, 0x00DF), // sharp s (deviation)
  (0x02B0, 0x02FF), // spacing modifier letters
  (0x03C2, 0x03C2), // final sigma (deviation)
  (0x1D2C, 0x1DBF), // phonetic extensions: modifier letters
  (0x200C, 0x200D), // zero width non-joiner and joiner (deviation)
  (0x2070, 0x209F), // superscripts and subscripts
  (0x2100, 0x214F), // letterlike symbols (Kelvin sign and the like)
  (0x2150, 0x218F), // number forms
  (0x2460, 0x24FF), // enclosed alphanumerics
  (0x2C7C, 0x2C7D), // Latin modifier letters mapped by NFKC
  (0x2D6F, 0x2D6F), // Tifinagh modifier letter
  (0x2F00, 0x2FDF), // Kangxi radicals
  (0x3131, 0x318F), // Hangul compatibility jamo
  (0x3200, 0x33FF), // enclosed CJK and CJK compatibility
  (0xA69C, 0xA69D), // Cyrillic modifier letters
  (0xA770, 0xA770), // modifier letter us
  (0xA7F2, 0xA7F4), // modifier capital letters
  (0xA7F8, 0xA7F9), // modifier letters
  (0xAB5C, 0xAB5F), // Latin modifier letters
  (0xF900, 0xFAFF), // CJK compatibility ideographs
  (0xFB00, 0xFDFF), // alphabetic and Arabic presentation forms A
  (0xFE00, 0xFE0F), // variation selectors
  (0xFE30, 0xFE4F), // CJK compatibility forms
  (0xFE50, 0xFE6F), // small form variants
  (0xFE70, 0xFEFF), // Arabic presentation forms B
  (0xFF00, 0xFFEF), // halfwidth and fullwidth forms
  (0x1D400, 0x1D7FF), // mathematical alphanumeric symbols
  (0x1E030, 0x1E08F), // Cyrillic extended-D modifier letters
  (0x1EE00, 0x1EEFF), // Arabic mathematical alphabetic symbols
  (0x1F100, 0x1F1FF), // enclosed alphanumeric supplement
  (0x2F800, 0x2FA1F), // CJK compatibility ideographs supplement
  (0xE0000, 0xE0FFF), // tags and variation selectors supplement
];

bool _isMapped(int c) {
  for (final (lo, hi) in _mappedRanges) {
    if (c >= lo && c <= hi) return true;
  }
  return false;
}

bool _isLdhChar(int c) =>
    (c >= 0x61 && c <= 0x7A) || (c >= 0x30 && c <= 0x39) || c == 0x2D;

/// Whether [label] (lowercase ASCII part, at least one non-ASCII character)
/// is a U-label in the supported IDNA subset.
bool _validULabel(String label) {
  final runes = label.runes.toList();
  if (runes.every((c) => c < 0x80)) return false;
  final nonAscii = StringBuffer();
  for (final c in runes) {
    if (c < 0x80) {
      if (!_isLdhChar(c)) return false;
    } else {
      if (_isMapped(c)) return false;
      nonAscii.writeCharCode(c);
    }
  }
  if (!_allowedUnicode.hasMatch(nonAscii.toString())) return false;
  if (_startsWithMark.hasMatch(label)) return false;
  if (runes.first == 0x2D || runes.last == 0x2D) return false;
  if (runes.length >= 4 && runes[2] == 0x2D && runes[3] == 0x2D) return false;
  return true;
}

/// Encodes a U-label (ASCII part already lowercase) to its `xn--` A-label,
/// or returns null when it is outside the supported subset or too long.
String? toALabel(String uLabel) {
  if (!_validULabel(uLabel)) return null;
  final encoded = punycodeEncode(uLabel);
  if (encoded == null) return null;
  final aLabel = 'xn--$encoded';
  return aLabel.length > _maxLabelLength ? null : aLabel;
}

/// Decodes an `xn--` A-label (lowercase) to its U-label when it is the
/// canonical encoding of a label in the supported subset; null otherwise.
String? toULabel(String aLabel) {
  if (!aLabel.startsWith('xn--') || aLabel.length > _maxLabelLength) {
    return null;
  }
  final body = aLabel.substring(4);
  final unicode = punycodeDecode(body);
  if (unicode == null || !_validULabel(unicode)) return null;
  if (punycodeEncode(unicode) != body) return null;
  return unicode;
}

/// The A-label form of one label, or null when it is not acceptable.
String? _normalizeLabel(String label) {
  if (label.isEmpty) return null;
  // Lowercase only ASCII; non-ASCII case is never folded (see above).
  final lowered = String.fromCharCodes(
    label.runes.map((c) => c >= 0x41 && c <= 0x5A ? c + 0x20 : c),
  );
  if (lowered.codeUnits.any((c) => c >= 0x80)) return toALabel(lowered);
  if (lowered.length > _maxLabelLength || !_ldhLabel.hasMatch(lowered)) {
    return null;
  }
  if (lowered.length >= 4 && lowered.substring(2, 4) == '--') {
    // Reserved LDH labels: only canonical A-labels are allowed.
    return toULabel(lowered) == null ? null : lowered;
  }
  return lowered;
}

/// Normalises [host] to lowercase ASCII with A-labels and no trailing dot, or
/// returns null when it is not a host name this library accepts.
///
/// Rejected: empty names and labels, more than one trailing dot, any URL
/// delimiter, escape or whitespace, IPv6 literals, names whose last label is
/// numeric (WHATWG URL parsers read those as IPv4 addresses, in decimal,
/// octal or hex, whole or shortened), and labels outside the rules above.
/// Single-label names are returned (they are host names); the allowlist
/// rejects them as patterns.
String? normalizeHostName(String host) {
  if (host.isEmpty || host.length > _maxNameLength * 4) return null;
  if (_structural.hasMatch(host)) return null;
  var name = host;
  if (name.endsWith('.')) name = name.substring(0, name.length - 1);
  if (name.isEmpty) return null;
  final out = <String>[];
  for (final label in name.split('.')) {
    final normalized = _normalizeLabel(label);
    if (normalized == null) return null;
    out.add(normalized);
  }
  if (_numericLastLabel.hasMatch(out.last)) return null;
  final result = out.join('.');
  return result.length > _maxNameLength ? null : result;
}

/// The last label of a name a WHATWG URL parser treats as IPv4: all decimal
/// digits, or `0x` followed by hex digits (possibly none).
final _numericLastLabel = RegExp(r'^(?:[0-9]+|0x[0-9a-f]*)$');

/// Whether [text] is, or a URL parser would read it as, an IP address
/// literal: IPv4 in any WHATWG form (`192.168.1.10`, `2130706433`, `0x7f.1`,
/// `0177.0.0.1`, `127.1`), or IPv6 with or without brackets (two or more
/// colons, so `host:port` is not mistaken for one). Used to give
/// such entries a precise error; [normalizeHostName] rejects them anyway.
bool looksLikeIpLiteral(String text) {
  var t = text.toLowerCase();
  if (t.startsWith('[') || ':'.allMatches(t).length >= 2) return true;
  if (t.endsWith('.')) t = t.substring(0, t.length - 1);
  if (t.isEmpty) return false;
  final last = t.split('.').last;
  return _numericLastLabel.hasMatch(last);
}
