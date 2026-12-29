/// The book details a book's own files carry (complete-book-details D1: the
/// file is the second source, after the user).
library;

import 'book_metadata.dart';
import 'metadata_reader.dart';

/// Narrator, series with its number and ISBN of a book made of [parts], from
/// their tags; null when no part has any. One part: its own tags. Several
/// parts: a value counts when the parts that have one agree on it, as for the
/// author, so a folder of mixed books gives none.
///
/// The values are as written; `LibraryRepository.fillMissingDetails` cleans,
/// bounds and checks them.
BookDetailValues? fileDetailsOf(List<AudioMetadata> parts) {
  final narrator = _agreed([for (final p in parts) _blankToNull(p.narrator)]);
  final series = _agreed([for (final p in parts) _blankToNull(p.series)]);
  final number = series == null
      ? null
      : _agreed([for (final p in parts) _blankToNull(p.seriesNumber)]);
  final isbn = _agreed([for (final p in parts) _blankToNull(p.isbn)]);
  if (narrator == null && series == null && isbn == null) return null;
  return BookDetailValues(
    narrators: narrator == null ? const [] : _names(narrator),
    series: series == null ? null : BookSeries(series, number),
    isbn: isbn,
  );
}

/// The author of [parts] under the same rule, or null.
String? fileAuthorOf(List<AudioMetadata> parts) =>
    _agreed([for (final p in parts) _blankToNull(p.author)]);

String? _blankToNull(String? value) {
  final text = value?.trim();
  return text == null || text.isEmpty ? null : text;
}

String? _agreed(List<String?> values) {
  final present = values.whereType<String>().toSet();
  return present.length == 1 ? present.single : null;
}

/// A narrator tag may name several people: `;` and ` & ` separate them.
List<String> _names(String tag) => [
  for (final name in tag.split(RegExp(r'\s*;\s*|\s+&\s+')))
    if (name.trim().isNotEmpty) name.trim(),
];
