/// The words of the Search tab's own chrome. Everything about sources, states
/// and results comes from the core `SearchStrings` and `section_text`; these
/// are the strings of the screen itself, which the core has no use for.
library;

import 'package:golpo_core/golpo_core.dart';

abstract final class SearchScreenText {
  /// Label of the search field (spoken and shown).
  static const fieldLabel = 'Search books';

  /// Tooltip and label of the clear control.
  static const clear = 'Clear search';

  /// Title of the initial state with no recent searches.
  static const initialTitle = 'Search for audiobooks';

  /// Message of the initial state.
  static const initialMessage =
      'Search your library and every plugin you have turned on at once.';

  /// Heading of the recent searches list.
  static const recentHeading = 'Recent searches';

  /// The action that empties the recent searches.
  static const clearAll = 'Clear all';

  /// Title of the confirmation that empties the recent searches.
  static const clearAllTitle = 'Clear recent searches?';

  /// Body of that confirmation.
  static const clearAllBody =
      'This removes every recent search on this device.';

  /// Cancel action of the confirmation.
  static const cancel = 'Cancel';

  /// Spoken label prefix of a recent entry: "Recent search dracula".
  static String recentLabel(String query) => 'Recent search $query';

  /// Action that runs a recent search again.
  static const searchAgain = 'Search again';

  /// Action that removes one recent search.
  static const remove = 'Remove';

  /// Note of a library-only search, linking to the plugin list.
  static const addPluginNote = 'Add a plugin to search catalogues';

  /// A section of a source that has not answered yet.
  static const searching = 'Searching';

  /// A section whose source answered with nothing.
  static const noMatches = 'No matches';

  /// Title when every source finished empty: "No results for dracula".
  static String noResults(String query) => 'No results for $query';

  /// First suggestion under [noResults].
  static const checkSpelling = 'Check the spelling';

  /// Second suggestion under [noResults] (opens the plugin list).
  static const addPlugin = 'Add a plugin';

  /// The note of a section: "Mock Store, 20 results".
  static String sectionNote(String name, int count) =>
      '$name, $count ${count == 1 ? 'result' : 'results'}';

  /// Spoken label of a section's "Show more" control.
  static String showMoreFrom(String name) => 'Show more results from $name';

  /// Joins the pieces of a result row's second line.
  static const lineSeparator = ' · ';

  /// A narrator line: "Narrated by Alan Smith".
  static String narratedBy(List<String> names) =>
      'Narrated by ${SearchStrings.people(names)}';

  /// A duration: "11 h 30 min", "45 min", "1 h".
  static String duration(int seconds) {
    final minutes = (seconds / 60).round();
    final h = minutes ~/ 60;
    final m = minutes % 60;
    if (h == 0) return '${m < 1 ? 1 : m} min';
    return m == 0 ? '$h h' : '$h h $m min';
  }
}
