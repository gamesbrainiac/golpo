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
    String? pluginId,
  }) : pluginId = pluginId ?? id;

  /// The built-in library source.
  static const library = SearchSource(
    id: 'library',
    displayName: SearchStrings.libraryName,
    kind: SearchSourceKind.library,
  );

  /// A search-capable plugin.
  const SearchSource.plugin({required this.id, required this.displayName})
    : kind = SearchSourceKind.plugin,
      pluginId = id;

  /// A `texts`-capability plugin. [id] is the plugin id, unless the plugin
  /// also has the `search` capability: then its text section is [id]
  /// `textSourceIdOf(pluginId)` (the two sections of one plugin need two ids)
  /// and [pluginId] names the plugin for the calls and the preferences.
  const SearchSource.text({
    required this.id,
    required this.displayName,
    String? pluginId,
  }) : kind = SearchSourceKind.text,
       pluginId = pluginId ?? id;

  /// The section id of the text section of a plugin that also has the
  /// `search` capability (its audiobook section keeps the plugin id).
  static String textSourceIdOf(String pluginId) => '$pluginId#texts';

  /// `library` or the plugin id; unique per section.
  final String id;

  /// The plugin this section belongs to (the calls, the "Include in search"
  /// choice and the sign-in go by it); the same as [id] except for the text
  /// section of a plugin that also searches audiobooks.
  final String pluginId;
  final String displayName;
  final SearchSourceKind kind;

  @override
  bool operator ==(Object other) =>
      other is SearchSource &&
      other.id == id &&
      other.pluginId == pluginId &&
      other.displayName == displayName &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(id, pluginId, displayName, kind);

  @override
  String toString() => 'SearchSource($id, ${kind.name})';
}
