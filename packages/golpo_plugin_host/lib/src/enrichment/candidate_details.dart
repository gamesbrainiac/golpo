/// What a metadata candidate says about a book, as values of the library
/// (complete-book-details design D2, D3 and D7).
///
/// Everything in a candidate comes from a plugin and is not trusted. The
/// contract has already checked types, lengths and characters; here a value
/// that cannot be true or cannot be shown is left out and the rest is kept.
/// The library checks every value once more before it stores it.
library;

import 'package:golpo_core/golpo_core.dart';

/// Details that belong to one recording, so two editions differ in them.
/// Author, series and description belong to the book itself.
const editionDetails = {
  MissingDetail.narrators,
  MissingDetail.publisher,
  MissingDetail.releaseDate,
  MissingDetail.language,
  MissingDetail.isbn,
};

/// The details [candidate] offers besides author and cover. The contract has
/// no ISBN in a candidate, so there is never one here. A release date in a
/// year after [now] is left out: the listener has the recording already.
BookDetailValues detailValuesOf(
  PluginMetadataCandidate candidate, {
  required DateTime now,
}) {
  final d = candidate.details;
  final description = d.description;
  final date = d.releaseDate;
  final series = d.series;
  return BookDetailValues(
    narrators: d.item.narrators,
    series: series == null
        ? null
        : BookSeries(series.name, _seriesNumber(series.position)),
    description: description == null ? null : withoutMarkup(description),
    publisher: d.publisher,
    releaseDate: date == null || date.year > now.year ? null : '$date',
    language: d.language,
  );
}

/// The authors of [candidate] as one line of at most [maxAuthorLength]
/// characters, names that no longer fit left out; null without an author.
String? authorLineOf(PluginMetadataCandidate candidate) {
  var line = '';
  for (final raw in candidate.details.item.authors) {
    final name = sanitizeDisplayText(raw);
    if (name == null) continue;
    final longer = line.isEmpty ? name : '$line, $name';
    if (longer.runes.length <= maxAuthorLength) line = longer;
  }
  return line.isEmpty ? null : line;
}

/// The length of [candidate]'s recording in milliseconds, or null when the
/// source gave none.
int? lengthMsOf(PluginMetadataCandidate candidate) {
  final seconds = candidate.details.item.durationSeconds;
  return seconds == null || seconds <= 0
      ? null
      : Duration(seconds: seconds).inMilliseconds;
}

/// `2` for 2.0, `1.5` for 1.5; null for no usable number.
String? _seriesNumber(double? position) {
  if (position == null || !position.isFinite || position < 0) return null;
  final whole = position.truncateToDouble() == position;
  return whole ? position.toStringAsFixed(0) : '$position';
}

final _hidden = RegExp(
  r'<(script|style)\b[^<>]*>[^<]*(?:</\1\s*>)?',
  caseSensitive: false,
);
final _break = RegExp(
  r'<br\b[^<>]*>|</(?:p|div|li|h[1-6])\s*>',
  caseSensitive: false,
);
final _tag = RegExp(r'<!--[^<>]*-->|</?[a-z][^<>]*>', caseSensitive: false);
final _entity = RegExp(
  '&(?:#([0-9]{1,7})|#x([0-9a-f]{1,6})|(amp|lt|gt|quot|apos|nbsp));',
  caseSensitive: false,
);
final _gaps = RegExp(r'[ \t]*\n[ \t]*\n\s*');

const _named = {
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'quot': '"',
  'apos': "'",
  'nbsp': ' ',
};

/// [text] without HTML tags and with its character references resolved.
/// Golpo shows descriptions as plain text, so tags would only be in the way.
/// Text without markup is returned as it is.
String withoutMarkup(String text) {
  if (!text.contains(_tag) && !text.contains(_entity)) return text;
  // Entities last: `&lt;b&gt;` is text about a tag and not a tag.
  return text
      .replaceAll(_hidden, '')
      .replaceAll(_break, '\n')
      .replaceAll(_tag, '')
      .replaceAllMapped(_entity, (m) {
        final name = m[3];
        if (name != null) return _named[name.toLowerCase()]!;
        final decimal = m[1];
        final code = decimal != null
            ? int.parse(decimal)
            : int.parse(m[2]!, radix: 16);
        // Control characters are removed when the text is stored.
        return code > 0x10FFFF ? '' : String.fromCharCode(code);
      })
      .replaceAll(_gaps, '\n\n')
      .trim();
}
