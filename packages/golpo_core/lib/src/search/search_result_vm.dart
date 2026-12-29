/// What a result row shows, built from a plugin item or a library book.
library;

import '../../library/models.dart';
import '../plugins/contracts/contracts.dart';
import 'library_duplicate.dart';
import 'search_badge.dart';
import 'search_source.dart';
import 'search_strings.dart';

/// One result row. It holds no price and no currency amount in any field.
final class SearchResultVm {
  const SearchResultVm({
    required this.source,
    required this.itemId,
    required this.title,
    this.authors = const [],
    this.narrators = const [],
    this.durationSeconds,
    this.coverUrl,
    this.coverPath,
    this.badge,
    this.libraryBookId,
    this.libraryMatch,
    this.formats = const [],
    this.formatOffers = const [],
    this.language,
    this.tags = const [],
  });

  /// From a validated text item: the "Free text" badge, the offered formats
  /// and no library link (a text is not an audiobook, so it is never matched
  /// to a library book).
  factory SearchResultVm.fromTextItem(SearchSource source, TextItem item) =>
      SearchResultVm(
        source: source,
        itemId: item.id,
        title: item.title,
        authors: List.unmodifiable(item.authors),
        badge: SearchBadge.freeText,
        formats: List.unmodifiable([
          for (final offer in item.formats)
            SearchStrings.formatName(offer.format),
        ]),
        formatOffers: List.unmodifiable(item.formats),
        language: item.language,
      );

  /// From a validated plugin item (the validator already dropped price items
  /// and bounded the text). An item whose credit cost is not positive has no
  /// badge.
  factory SearchResultVm.fromPluginItem(
    SearchSource source,
    PluginBookItem item,
  ) => SearchResultVm(
    source: source,
    itemId: item.id,
    title: item.title,
    authors: List.unmodifiable(item.authors),
    narrators: List.unmodifiable(item.narrators),
    durationSeconds: item.durationSeconds,
    coverUrl: item.coverUrl,
    badge: badgeForAvailability(item.availability),
    tags: List.unmodifiable(item.tags),
  );

  /// From a library book; its badge is "Play".
  factory SearchResultVm.fromLibraryBook(LibraryBook book) => SearchResultVm(
    source: SearchSource.library,
    itemId: book.id,
    title: book.title,
    authors: book.author == null || book.author!.isEmpty
        ? const []
        : List.unmodifiable([book.author!]),
    coverPath: book.coverPath,
    badge: SearchBadge.play,
    libraryBookId: book.id,
  );

  final SearchSource source;

  /// The plugin's item id, or the library book id.
  final String itemId;
  final String title;
  final List<String> authors;
  final List<String> narrators;
  final int? durationSeconds;

  /// Plugin cover, to be loaded by the host under the plugin's allowlist.
  final Uri? coverUrl;

  /// Library cover path relative to the storage root.
  final String? coverPath;

  /// Null when the item has no badge.
  final SearchBadge? badge;

  /// The formats a text result is offered in ("EPUB", "TXT"); empty for an
  /// audiobook row.
  final List<String> formats;

  /// The formats of a text result with their sizes (null when unknown), in
  /// the plugin's order; empty for an audiobook row.
  final List<TextFormatOffer> formatOffers;

  /// The text's canonical BCP 47 tag ("en"), null when the plugin gave none;
  /// always null on a non-text row. Say it with [SearchStrings.languageName].
  final String? language;

  /// The plugin's own tags ("M4B"), already bounded and checked by the
  /// validator; empty on a library or text row. They are the plugin's words:
  /// never shown in the style of [badge].
  final List<String> tags;

  /// Whether this row is a text result.
  bool get isText => source.kind == SearchSourceKind.text;

  /// The library book a tap opens: a library row's own book, or the book an
  /// EXACT duplicate match found. Null: tapping opens the plugin detail.
  final String? libraryBookId;

  /// Set on a plugin row that matches a library book (see
  /// [withLibraryMatch]); null on every other row.
  final LibraryMatchKind? libraryMatch;

  /// The hint text of a title-and-author match, else null.
  String? get libraryHint => libraryMatch == LibraryMatchKind.possible
      ? SearchStrings.possiblyInLibrary
      : null;

  /// This row annotated with [match]. EXACT: the badge becomes "In your
  /// library" and a tap opens the book. POSSIBLE: only the hint is added; the
  /// badge, the action and the position are untouched.
  SearchResultVm withLibraryMatch(LibraryMatch match) => SearchResultVm(
    source: source,
    itemId: itemId,
    title: title,
    authors: authors,
    narrators: narrators,
    durationSeconds: durationSeconds,
    coverUrl: coverUrl,
    coverPath: coverPath,
    badge: match.kind == LibraryMatchKind.exact ? SearchBadge.inLibrary : badge,
    libraryBookId: match.kind == LibraryMatchKind.exact
        ? match.bookId
        : libraryBookId,
    libraryMatch: match.kind,
    formats: formats,
    formatOffers: formatOffers,
    language: language,
    tags: tags,
  );

  /// The row's accessibility label: title, authors, source, badge and the
  /// plugin's tags, each part left out when empty, for example
  /// "Dracula, Bram Stoker, Mock Store, 1 credit, M4B". The tags come after
  /// everything the app says itself.
  String get spokenLabel => [
    title,
    if (authors.isNotEmpty) SearchStrings.people(authors),
    source.displayName,
    ?badge?.spokenLabel,
    if (formats.isNotEmpty) SearchStrings.people(formats),
    if (libraryMatch == LibraryMatchKind.possible)
      SearchStrings.possiblyInLibrarySpoken,
    ...tags,
  ].join(SearchStrings.spokenSeparator);

  @override
  bool operator ==(Object other) =>
      other is SearchResultVm &&
      other.source == source &&
      other.itemId == itemId &&
      other.title == title &&
      _same(other.authors, authors) &&
      _same(other.narrators, narrators) &&
      other.durationSeconds == durationSeconds &&
      other.coverUrl == coverUrl &&
      other.coverPath == coverPath &&
      other.badge == badge &&
      _same(other.formats, formats) &&
      _same(other.formatOffers, formatOffers) &&
      other.libraryBookId == libraryBookId &&
      other.libraryMatch == libraryMatch &&
      other.language == language &&
      _same(other.tags, tags);

  @override
  int get hashCode => Object.hash(
    source,
    itemId,
    title,
    Object.hashAll(authors),
    Object.hashAll(narrators),
    durationSeconds,
    coverUrl,
    coverPath,
    badge,
    Object.hashAll(formats),
    Object.hashAll(formatOffers),
    libraryBookId,
    libraryMatch,
    language,
    Object.hashAll(tags),
  );

  @override
  String toString() => 'SearchResultVm(${source.id}, $itemId, "$title")';
}

bool _same<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
