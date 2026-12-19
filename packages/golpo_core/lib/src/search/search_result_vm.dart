/// What a result row shows, built from a plugin item or a library book.
library;

import '../../library/models.dart';
import '../plugins/contracts/contracts.dart';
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
  });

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

  /// The row's accessibility label: title, authors, source and badge, each
  /// part left out when empty, for example
  /// "Dracula, Bram Stoker, Mock Store, 1 credit".
  String get spokenLabel => [
    title,
    if (authors.isNotEmpty) SearchStrings.people(authors),
    source.displayName,
    ?badge?.spokenLabel,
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
      other.badge == badge;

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
  );

  @override
  String toString() => 'SearchResultVm(${source.id}, $itemId, "$title")';
}

bool _same(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
