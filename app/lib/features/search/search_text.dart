/// The words of the Search tab's own chrome. Everything about sources, states
/// and results comes from the core `SearchStrings` and `section_text`; these
/// are the strings of the screen itself, which the core has no use for.
library;

import 'package:golpo/features/plugins/detail/plugin_detail_text.dart';
import 'package:golpo_core/golpo_core.dart';

abstract final class SearchScreenText {
  /// Label of the search field (spoken and shown).
  static const fieldLabel = 'Search books';

  /// Tooltip and label of the clear control.
  static const clear = 'Clear search';

  /// The control beside the field that closes the keyboard on iPhone and
  /// iPad.
  static const done = 'Done';

  /// What a screen reader says for it.
  static const doneLabel = 'Done, close the keyboard';

  /// Title of the initial state with no recent searches.
  static const initialTitle = 'Search for audiobooks';

  /// Message of the initial state.
  static const initialMessage =
      'Search your library and every plugin you have turned on at once.';

  /// Message of the initial state while no plugin can search.
  static const libraryOnlyMessage =
      'Search looks in your library. Add a plugin to search catalogues too.';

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

  /// Plugins wait until the typing stops; the library answers already.
  static const pluginsWait = 'Plugins are searched when you stop typing';

  /// The query is so short that plugins wait for the user.
  static const pluginsWaitShort =
      'Plugins are searched by themselves from $minPluginQueryLetters letters '
      'on';

  /// The line that says why plugins have not been asked for [query] yet.
  static String waitingLine(String query) =>
      asksPluginsByItself(query) ? pluginsWait : pluginsWaitShort;

  /// The control under [waitingLine]: the same as Search on the keyboard.
  static const searchNow = 'Search now';

  /// What a screen reader says for [searchNow].
  static const searchNowLabel = 'Search now in your plugins';

  /// Tooltip and label of the control that asks every source again.
  static const refresh = 'Refresh results';

  /// A section whose source answered with nothing.
  static const noMatches = 'No matches';

  /// Title when every source finished empty: "No results for dracula".
  static String noResults(String query) => 'No results for $query';

  /// First suggestion under [noResults].
  static const checkSpelling = 'Check the spelling';

  /// Second suggestion under [noResults], and the action beside
  /// [libraryOnlyMessage] (opens the plugin list).
  static const addPlugin = 'Add a plugin';

  /// The note of a section: "Mock Store, 20 results".
  static String sectionNote(String name, int count) =>
      '$name, $count ${count == 1 ? 'result' : 'results'}';

  /// Spoken label of a section's "Show more" control.
  static String showMoreFrom(String name) => 'Show more results from $name';

  /// Chip that shows every source's section.
  static const allChip = 'All';

  /// Spoken label of a source chip whose section has a problem.
  static String chipProblem(String name) => '$name, problem';

  /// Tooltip and label of the control that opens the sources sheet.
  static const sourcesButton = 'Choose search sources';

  /// Title of the sources sheet.
  static const sourcesTitle = 'Search sources';

  /// The privacy note of the sources sheet (the feature file's wording; the
  /// spec only requires that the sheet say the query text goes to the
  /// declared domains).
  static const privacyNote =
      'Your query text is sent to the domains each included plugin declares.';

  /// Spoken label of an include toggle: "Include Mock Store in search".
  static String includeLabel(String name) => 'Include $name in search';

  /// The sources sheet when no plugin can search.
  static const noSearchPlugins = 'No plugin can search yet.';

  /// The line of a texts plugin in the sources sheet.
  static const textsLine = 'Searches free texts';

  /// The domains line of a source in the sheet.
  static String domainsLine(
    List<String> domains, {
    bool anyWebsiteByUser = false,
  }) => domains.isEmpty
      ? 'No domains declared'
      : [
          if (anyWebsiteByUser) anyWebsiteByUserLine,
          if (domains.contains(anyHostPermission)) anyWebsiteLine,
          ...namedDomains(domains),
        ].join(', ');

  /// What a section's control says when its rate-limit wait is over.
  static String rateLimitLifted(String name) => 'You can try $name again';

  /// Spoken form of [duration]: "11 hours 30 minutes".
  static String durationSpoken(int seconds) {
    final minutes = (seconds / 60).round();
    final h = minutes ~/ 60;
    final m = minutes % 60;
    String unit(int n, String word) => '$n $word${n == 1 ? '' : 's'}';
    if (h == 0) return unit(m < 1 ? 1 : m, 'minute');
    return m == 0 ? unit(h, 'hour') : '${unit(h, 'hour')} ${unit(m, 'minute')}';
  }

  /// Spoken label of a recent entry's remove control.
  static String removeLabel(String query) => 'Remove $query';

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
