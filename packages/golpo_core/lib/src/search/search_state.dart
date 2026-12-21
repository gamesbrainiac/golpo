/// The whole state of one search.
library;

import 'search_source.dart';
import 'search_strings.dart';
import 'source_state.dart';

/// A source and its state, in the section order.
final class SearchSection {
  const SearchSection(this.source, this.state);

  final SearchSource source;
  final SourceState state;

  @override
  bool operator ==(Object other) =>
      other is SearchSection && other.source == source && other.state == state;

  @override
  int get hashCode => Object.hash(source, state);

  @override
  String toString() => 'SearchSection(${source.id}, $state)';
}

/// An immutable snapshot: the query, its generation and the sections in fixed
/// order (library first, then plugin order). Late arrivals replace a section's
/// state without reordering.
final class SearchState {
  SearchState({
    required this.query,
    required this.generation,
    required List<SearchSection> sections,
    this.offline = false,
  }) : sections = List.unmodifiable(sections);

  /// Nothing searched yet.
  SearchState.initial() : this(query: '', generation: 0, sections: const []);

  final String query;

  /// Increases with every issued query; results of an older one are stale.
  final int generation;
  final List<SearchSection> sections;

  /// Whether the query ran without connectivity: only the library was
  /// searched and the offline banner shows.
  final bool offline;

  /// The banner text while [offline], else null.
  String? get banner => offline ? SearchStrings.offlineBanner : null;

  /// The state of [source], or null when it is not part of this search.
  SourceState? stateOf(String sourceId) {
    for (final s in sections) {
      if (s.source.id == sourceId) return s.state;
    }
    return null;
  }

  /// A copy with [state] for the section of [sourceId] (same position).
  SearchState withSourceState(String sourceId, SourceState state) =>
      SearchState(
        query: query,
        generation: generation,
        offline: offline,
        sections: [
          for (final s in sections)
            s.source.id == sourceId ? SearchSection(s.source, state) : s,
        ],
      );

  /// A copy with the offline flag set to [value].
  SearchState withOffline({required bool value}) => SearchState(
    query: query,
    generation: generation,
    sections: sections,
    offline: value,
  );

  /// Whether every source has finished (none is idle or searching).
  bool get isComplete => sections.every(
    (s) =>
        s.state.status != SourceStatus.idle &&
        s.state.status != SourceStatus.searching,
  );

  @override
  bool operator ==(Object other) =>
      other is SearchState &&
      other.query == query &&
      other.generation == generation &&
      other.offline == offline &&
      other.sections.length == sections.length &&
      [
        for (var i = 0; i < sections.length; i++)
          sections[i] == other.sections[i],
      ].every((same) => same);

  @override
  int get hashCode =>
      Object.hash(query, generation, offline, Object.hashAll(sections));

  @override
  String toString() => 'SearchState("$query", gen $generation, $sections)';
}
