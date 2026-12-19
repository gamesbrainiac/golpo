/// Where search results come from.
library;

import 'search_strings.dart';

/// The kinds of source.
enum SearchSourceKind { library, plugin, text }

/// The library or one plugin.
final class SearchSource {
  const SearchSource({
    required this.id,
    required this.displayName,
    required this.kind,
  });

  /// The built-in library source.
  static const library = SearchSource(
    id: 'library',
    displayName: SearchStrings.libraryName,
    kind: SearchSourceKind.library,
  );

  /// A search-capable plugin.
  const SearchSource.plugin({required this.id, required this.displayName})
    : kind = SearchSourceKind.plugin;

  /// A `texts`-capability plugin.
  const SearchSource.text({required this.id, required this.displayName})
    : kind = SearchSourceKind.text;

  /// `library` or the plugin id.
  final String id;
  final String displayName;
  final SearchSourceKind kind;

  @override
  bool operator ==(Object other) =>
      other is SearchSource &&
      other.id == id &&
      other.displayName == displayName &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(id, displayName, kind);

  @override
  String toString() => 'SearchSource($id, ${kind.name})';
}
