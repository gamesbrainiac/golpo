/// Display-string sanitising and the shared value rules (task 4.2).
///
/// Every string a plugin returns is shown in the UI, so control characters,
/// bidirectional overrides and isolates, zero-width and format characters,
/// line separators, tag characters, noncharacters and unpaired surrogates are
/// removed; tabs and line breaks become spaces (or `\n` in multi-line text).
/// Ids are not sanitised: they are accepted only when sanitising would not
/// change them.
library;

import 'contract_limits.dart';

/// How a display string is cleaned.
enum TextShape {
  /// One line: tabs and line breaks become spaces.
  singleLine,

  /// Line breaks are kept as `\n`.
  multiLine,
}

bool _isStripped(int c) {
  if (c < 0x20) return c < 0x09 || c > 0x0D;
  return c == 0x7F ||
      (c >= 0x80 && c <= 0x9F) ||
      c == 0x00AD ||
      c == 0x061C ||
      c == 0x180E ||
      (c >= 0x200B && c <= 0x200F) ||
      (c >= 0x2028 && c <= 0x202E) ||
      (c >= 0x2060 && c <= 0x206F) ||
      (c >= 0xD800 && c <= 0xDFFF) ||
      (c >= 0xFDD0 && c <= 0xFDEF) ||
      c == 0xFEFF ||
      (c >= 0xFFF9 && c <= 0xFFFB) ||
      (c & 0xFFFE) == 0xFFFE ||
      (c >= 0xE0000 && c <= 0xE0FFF);
}

/// Whether [text] contains anything [sanitizeDisplayText] would change.
bool _needsCleaning(String text) {
  for (final c in text.runes) {
    if (_isStripped(c) || (c >= 0x09 && c <= 0x0D)) return true;
  }
  return false;
}

/// [raw] cleaned for display and trimmed. Null when the result is empty.
String? sanitizeDisplayText(
  String raw, {
  TextShape shape = TextShape.singleLine,
}) {
  final out = StringBuffer();
  final runes = raw.runes.toList(growable: false);
  for (var i = 0; i < runes.length; i++) {
    final c = runes[i];
    if (c == 0x0D) {
      if (i + 1 < runes.length && runes[i + 1] == 0x0A) continue;
      out.write(shape == TextShape.multiLine ? '\n' : ' ');
    } else if (c == 0x0A) {
      out.write(shape == TextShape.multiLine ? '\n' : ' ');
    } else if (c == 0x09 || c == 0x0B || c == 0x0C) {
      out.write(' ');
    } else if (!_isStripped(c)) {
      out.writeCharCode(c);
    }
  }
  final result = out.toString().trim();
  return result.isEmpty ? null : result;
}

/// Outcome of [readDisplayText].
typedef TextOutcome = ({String? text, bool truncated, bool tooLong});

/// Sanitises [raw] and applies [maxLength] (code points). Over-long text is
/// cut when [truncate] is set (and reported), otherwise refused.
TextOutcome readDisplayText(
  String raw, {
  required int maxLength,
  TextShape shape = TextShape.singleLine,
  bool truncate = false,
}) {
  if (raw.length > maxLength * ContractLimits.rawLengthFactor && !truncate) {
    return (text: null, truncated: false, tooLong: true);
  }
  final input =
      truncate && raw.length > maxLength * ContractLimits.rawLengthFactor
      ? raw.substring(0, maxLength * ContractLimits.rawLengthFactor)
      : raw;
  final clean = sanitizeDisplayText(input, shape: shape);
  if (clean == null) return (text: null, truncated: false, tooLong: false);
  final runes = clean.runes.toList(growable: false);
  if (runes.length <= maxLength) {
    return (text: clean, truncated: false, tooLong: false);
  }
  if (!truncate) return (text: null, truncated: false, tooLong: true);
  final cut = String.fromCharCodes(runes.take(maxLength)).trimRight();
  return (text: cut, truncated: true, tooLong: false);
}

/// Whether [id] is acceptable as an opaque id: non-empty, within
/// [maxLength] code points, and unchanged by single-line sanitising (no
/// control, format or bidi characters, no tabs or line breaks, no leading or
/// trailing space).
bool isValidOpaqueId(String id, {int maxLength = ContractLimits.idMaxLength}) {
  if (id.isEmpty || id.length > maxLength * 2) return false;
  if (id.runes.length > maxLength) return false;
  if (_needsCleaning(id)) return false;
  return id == id.trim();
}

/// Lowercase ASCII BCP 47 syntax check and canonical case, or null.
///
/// Accepts `language[-script][-region][-variant...]` with 2-3 letter
/// language, 4 letter script, 2 letter or 3 digit region and 5-8 character or
/// digit-led 4 character variants, at most 35 characters in all. Grandfathered
/// and extension tags are not accepted.
String? canonicalLanguageTag(String tag) {
  if (tag.isEmpty || tag.length > ContractLimits.languageMaxLength) return null;
  final parts = tag.split('-');
  if (!RegExp(r'^[A-Za-z]{2,3}$').hasMatch(parts.first)) return null;
  final out = <String>[parts.first.toLowerCase()];
  var i = 1;
  if (i < parts.length && RegExp(r'^[A-Za-z]{4}$').hasMatch(parts[i])) {
    final s = parts[i];
    out.add('${s[0].toUpperCase()}${s.substring(1).toLowerCase()}');
    i++;
  }
  if (i < parts.length &&
      RegExp(r'^(?:[A-Za-z]{2}|[0-9]{3})$').hasMatch(parts[i])) {
    out.add(parts[i].toUpperCase());
    i++;
  }
  for (; i < parts.length; i++) {
    if (!RegExp(r'^(?:[A-Za-z0-9]{5,8}|[0-9][A-Za-z0-9]{3})$')
        .hasMatch(parts[i])) {
      return null;
    }
    out.add(parts[i].toLowerCase());
  }
  return out.join('-');
}

/// A release date with the precision the plugin gave: `YYYY`, `YYYY-MM` or
/// `YYYY-MM-DD`.
final class PluginReleaseDate {
  const PluginReleaseDate(this.year, [this.month, this.day]);

  final int year;
  final int? month;
  final int? day;

  /// Parses and checks the calendar (leap years included), or null.
  static PluginReleaseDate? tryParse(String text) {
    final m = RegExp(r'^([0-9]{4})(?:-([0-9]{2})(?:-([0-9]{2}))?)?$')
        .firstMatch(text);
    if (m == null) return null;
    final year = int.parse(m[1]!);
    final month = m[2] == null ? null : int.parse(m[2]!);
    final day = m[3] == null ? null : int.parse(m[3]!);
    if (year < ContractLimits.minYear || year > ContractLimits.maxYear) {
      return null;
    }
    if (month != null && (month < 1 || month > 12)) return null;
    if (day != null) {
      final last = DateTime.utc(year, month! + 1, 0).day;
      if (day < 1 || day > last) return null;
    }
    return PluginReleaseDate(year, month, day);
  }

  @override
  bool operator ==(Object other) =>
      other is PluginReleaseDate &&
      other.year == year &&
      other.month == month &&
      other.day == day;

  @override
  int get hashCode => Object.hash(year, month, day);

  /// ISO 8601 text at the given precision.
  @override
  String toString() {
    final b = StringBuffer(year.toString().padLeft(4, '0'));
    if (month != null) b.write('-${month.toString().padLeft(2, '0')}');
    if (day != null) b.write('-${day.toString().padLeft(2, '0')}');
    return b.toString();
  }
}

final _timestamp = RegExp(
  r'^([0-9]{4})-([0-9]{2})-([0-9]{2})T([0-9]{2}):([0-9]{2}):([0-9]{2})'
  r'(?:\.([0-9]{1,9}))?(Z|[+-][0-9]{2}:[0-9]{2})$',
);

/// Parses an RFC 3339 timestamp with a mandatory `Z` or `+hh:mm` offset into
/// a UTC [DateTime] (fractions are cut to milliseconds), or null. Years
/// outside `ContractLimits.minYear..maxYear`, impossible dates and times
/// (`24:00`, second 60) are refused. Shared with the descriptor `expiresAt`.
DateTime? parseContractTimestamp(String text) {
  if (text.length > ContractLimits.timestampMaxLength) return null;
  final m = _timestamp.firstMatch(text);
  if (m == null) return null;
  final year = int.parse(m[1]!);
  final month = int.parse(m[2]!);
  final day = int.parse(m[3]!);
  final hour = int.parse(m[4]!);
  final minute = int.parse(m[5]!);
  final second = int.parse(m[6]!);
  if (year < ContractLimits.minYear || year > ContractLimits.maxYear) {
    return null;
  }
  if (month < 1 || month > 12) return null;
  if (hour > 23 || minute > 59 || second > 59) return null;
  if (day < 1 || day > DateTime.utc(year, month + 1, 0).day) return null;
  var offsetMinutes = 0;
  final zone = m[8]!;
  if (zone != 'Z') {
    final oh = int.parse(zone.substring(1, 3));
    final om = int.parse(zone.substring(4, 6));
    if (oh > 23 || om > 59) return null;
    offsetMinutes = (oh * 60 + om) * (zone[0] == '-' ? -1 : 1);
  }
  final fraction = m[7] ?? '';
  final millis = fraction.isEmpty
      ? 0
      : int.parse(fraction.padRight(3, '0').substring(0, 3));
  final local = DateTime.utc(year, month, day, hour, minute, second, millis);
  return local.subtract(Duration(minutes: offsetMinutes));
}
