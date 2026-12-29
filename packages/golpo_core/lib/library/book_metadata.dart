/// What the library knows about a book besides its title, and where each
/// value came from (complete-book-details design D1).
///
/// Descriptions come from outside and can be long: they are bounded here, and
/// no `toString` or error message in this file carries a value, so none ends
/// up in a log.
library;

import 'dart:convert';

import '../src/plugins/contracts/contract_equality.dart';
import '../src/plugins/contracts/contract_limits.dart';
import '../src/plugins/contracts/contract_text.dart';

/// A detail of a book that may be missing. The names are stored in the
/// database and in backups: never rename one.
enum MissingDetail {
  author,
  cover,
  narrators,
  series,
  description,
  publisher,
  releaseDate,
  language,
  isbn,
}

/// Bounds of the stored details, in characters. A longer description of a file
/// or a plugin is cut; any other value of theirs over its bound is left out.
abstract final class BookDetailLimits {
  static const maxDescriptionLength = ContractLimits.descriptionMaxLength;
  static const maxNarrators = ContractLimits.maxPeople;
  static const maxNarratorLength = ContractLimits.personNameMaxLength;
  static const maxSeriesNameLength = ContractLimits.seriesNameMaxLength;
  static const maxSeriesNumberLength = 32;
  static const maxPublisherLength = ContractLimits.publisherMaxLength;
}

/// Who a value came from, most trusted first.
enum DetailOrigin { user, file, plugin }

/// Where a value came from: the user, the book's own file or one plugin.
final class DetailSource {
  const DetailSource.user() : origin = DetailOrigin.user, pluginId = null;

  const DetailSource.file() : origin = DetailOrigin.file, pluginId = null;

  const DetailSource.plugin(String this.pluginId)
    : origin = DetailOrigin.plugin;

  final DetailOrigin origin;

  /// The plugin's id, only for [DetailOrigin.plugin].
  final String? pluginId;

  @override
  bool operator ==(Object other) =>
      other is DetailSource &&
      other.origin == origin &&
      other.pluginId == pluginId;

  @override
  int get hashCode => Object.hash(origin, pluginId);

  @override
  String toString() =>
      pluginId == null ? origin.name : '${origin.name}($pluginId)';
}

/// The series of a book. Name and number are one detail, so a number never
/// stands beside the series of another source.
final class BookSeries {
  const BookSeries(this.name, [this.number]);

  final String name;

  /// The place in the series as written, such as `2`, `0.5` or `1-3`.
  final String? number;

  @override
  bool operator ==(Object other) =>
      other is BookSeries && other.name == name && other.number == number;

  @override
  int get hashCode => Object.hash(name, number);

  @override
  String toString() => 'BookSeries($name, $number)';
}

/// One detail of a book: its value and where that came from.
///
/// Without a [value] the detail is either not known or [isCleared].
final class BookDetail<T extends Object> {
  const BookDetail(this.value, this.source);

  /// Nothing is known about it.
  const BookDetail.unknown() : value = null, source = null;

  final T? value;

  /// Null when there is no value, and for an author or cover stored before
  /// Golpo remembered where it came from.
  final DetailSource? source;

  /// Whether the user removed the value; nothing fills it again.
  bool get isCleared => value == null && source?.origin == DetailOrigin.user;
}

/// The details of a book with their sources, from
/// `LibraryRepository.getMetadata`.
final class BookMetadata {
  const BookMetadata({
    this.author = const BookDetail.unknown(),
    this.cover = const BookDetail.unknown(),
    this.narrators = const BookDetail.unknown(),
    this.series = const BookDetail.unknown(),
    this.description = const BookDetail.unknown(),
    this.publisher = const BookDetail.unknown(),
    this.releaseDate = const BookDetail.unknown(),
    this.language = const BookDetail.unknown(),
    this.isbn = const BookDetail.unknown(),
  });

  final BookDetail<String> author;

  /// The cover's path relative to the storage root.
  final BookDetail<String> cover;
  final BookDetail<List<String>> narrators;
  final BookDetail<BookSeries> series;
  final BookDetail<String> description;
  final BookDetail<String> publisher;

  /// `YYYY`, `YYYY-MM` or `YYYY-MM-DD`.
  final BookDetail<String> releaseDate;

  /// BCP 47 tag.
  final BookDetail<String> language;

  /// ISBN-10 or ISBN-13 without separators.
  final BookDetail<String> isbn;

  /// The detail named [field].
  BookDetail<Object> operator [](MissingDetail field) => switch (field) {
    MissingDetail.author => author,
    MissingDetail.cover => cover,
    MissingDetail.narrators => narrators,
    MissingDetail.series => series,
    MissingDetail.description => description,
    MissingDetail.publisher => publisher,
    MissingDetail.releaseDate => releaseDate,
    MissingDetail.language => language,
    MissingDetail.isbn => isbn,
  };
}

/// The values one candidate (a file's tags or one match of one plugin) offers
/// to `LibraryRepository.fillMissingDetails`.
final class BookDetailValues {
  const BookDetailValues({
    this.narrators = const [],
    this.series,
    this.description,
    this.publisher,
    this.releaseDate,
    this.language,
    this.isbn,
  });

  final List<String> narrators;
  final BookSeries? series;
  final String? description;
  final String? publisher;

  /// `YYYY`, `YYYY-MM` or `YYYY-MM-DD`.
  final String? releaseDate;

  /// BCP 47 tag.
  final String? language;

  /// ISBN-10 or ISBN-13, separators allowed.
  final String? isbn;

  /// The values by field.
  Map<MissingDetail, Object?> get byField => {
    MissingDetail.narrators: narrators,
    MissingDetail.series: series,
    MissingDetail.description: description,
    MissingDetail.publisher: publisher,
    MissingDetail.releaseDate: releaseDate,
    MissingDetail.language: language,
    MissingDetail.isbn: isbn,
  };

  @override
  bool operator ==(Object other) =>
      other is BookDetailValues &&
      listsEqual(other.narrators, narrators) &&
      other.series == series &&
      other.description == description &&
      other.publisher == publisher &&
      other.releaseDate == releaseDate &&
      other.language == language &&
      other.isbn == isbn;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(narrators),
    series,
    description,
    publisher,
    releaseDate,
    language,
    isbn,
  );
}

/// Why a value cannot be stored.
enum DetailProblem {
  /// Longer, or more entries, than [BookDetailLimits] allows.
  tooLong,

  /// Not a date, a language tag or an ISBN.
  invalid,
}

/// The text stored for a value; null for a blank one or with a problem.
typedef EncodedDetail = ({String? text, DetailProblem? problem});

const EncodedDetail _blank = (text: null, problem: null);
const EncodedDetail _tooLong = (text: null, problem: DetailProblem.tooLong);
const EncodedDetail _invalid = (text: null, problem: DetailProblem.invalid);

/// Cleans and checks [value] of [field] for storing. With [lenient] (a file or
/// a plugin) a long description is cut and a bad part of a value is left out;
/// without it (the user) either is a problem. Author and cover are not stored
/// this way.
EncodedDetail encodeDetail(
  MissingDetail field,
  Object? value, {
  required bool lenient,
}) => switch ((field, value)) {
  (_, null) => _blank,
  (MissingDetail.narrators, final List<Object?> names) => _narrators(
    names,
    lenient,
  ),
  (MissingDetail.series, final BookSeries series) => _series(series, lenient),
  (MissingDetail.description, final String text) => _text(
    text,
    BookDetailLimits.maxDescriptionLength,
    shape: TextShape.multiLine,
    truncate: lenient,
  ),
  (MissingDetail.publisher, final String text) => _text(
    text,
    BookDetailLimits.maxPublisherLength,
  ),
  (MissingDetail.releaseDate, final String text) => _checked(
    text,
    (t) => PluginReleaseDate.tryParse(t)?.toString(),
  ),
  (MissingDetail.language, final String text) => _checked(
    text,
    canonicalLanguageTag,
  ),
  (MissingDetail.isbn, final String text) => _checked(text, normalizeIsbn),
  _ => _invalid,
};

EncodedDetail _text(
  String raw,
  int maxLength, {
  TextShape shape = TextShape.singleLine,
  bool truncate = false,
}) {
  final r = readDisplayText(
    raw,
    maxLength: maxLength,
    shape: shape,
    truncate: truncate,
  );
  return r.tooLong ? _tooLong : (text: r.text, problem: null);
}

EncodedDetail _checked(String raw, String? Function(String) parse) {
  final text = raw.trim();
  if (text.isEmpty) return _blank;
  final parsed = parse(text);
  return parsed == null ? _invalid : (text: parsed, problem: null);
}

EncodedDetail _narrators(List<Object?> names, bool lenient) {
  final kept = <String>[];
  for (final raw in names) {
    if (raw is! String) {
      if (lenient) continue;
      return _invalid;
    }
    final name = _text(raw, BookDetailLimits.maxNarratorLength);
    if (name.problem != null && !lenient) return name;
    final text = name.text;
    if (text == null || kept.contains(text)) continue;
    if (kept.length == BookDetailLimits.maxNarrators) {
      if (lenient) break;
      return _tooLong;
    }
    kept.add(text);
  }
  return kept.isEmpty ? _blank : (text: jsonEncode(kept), problem: null);
}

EncodedDetail _series(BookSeries series, bool lenient) {
  final name = _text(series.name, BookDetailLimits.maxSeriesNameLength);
  if (name.text == null) return name;
  final number = _text(
    series.number ?? '',
    BookDetailLimits.maxSeriesNumberLength,
  );
  if (number.problem != null && !lenient) return number;
  return (
    text: jsonEncode({
      'name': name.text,
      if (number.text != null) 'number': number.text,
    }),
    problem: null,
  );
}

/// The value [encodeDetail] stored as [text], or null when it is damaged.
Object? decodeDetail(MissingDetail field, String text) {
  if (field != MissingDetail.narrators && field != MissingDetail.series) {
    return text;
  }
  try {
    return switch (jsonDecode(text)) {
      final List<Object?> names when field == MissingDetail.narrators =>
        List<String>.unmodifiable(names.cast<String>().toList()),
      {'name': final String name, 'number': final String number}
          when field == MissingDetail.series =>
        BookSeries(name, number),
      {'name': final String name} when field == MissingDetail.series =>
        BookSeries(name),
      _ => null,
    };
  } on Object {
    return null;
  }
}

/// [text] as an ISBN-10 or ISBN-13 without separators, or null when its
/// length or check digit is wrong.
String? normalizeIsbn(String text) {
  final digits = text
      .replaceFirst(
        RegExp(r'^(?:urn:isbn:|isbn(?:-1[03])?:?\s*)', caseSensitive: false),
        '',
      )
      .replaceAll(RegExp(r'[\s\-\u2010-\u2015]'), '')
      .toUpperCase();
  int digit(int i) => digits[i] == 'X' ? 10 : int.parse(digits[i]);
  var sum = 0;
  if (RegExp(r'^[0-9]{9}[0-9X]$').hasMatch(digits)) {
    for (var i = 0; i < 10; i++) {
      sum += digit(i) * (10 - i);
    }
    return sum % 11 == 0 ? digits : null;
  }
  if (RegExp(r'^97[89][0-9]{10}$').hasMatch(digits)) {
    for (var i = 0; i < 13; i++) {
      sum += digit(i) * (i.isEven ? 1 : 3);
    }
    return sum % 10 == 0 ? digits : null;
  }
  return null;
}
