/// Search preferences kept in the settings store: whether history is saved
/// and which plugins take part in search (add-search-and-downloads design D4;
/// spec "Choosing search sources" and "Recent searches").
///
/// Both live as key/value settings rows, not tables, and both stay out of the
/// library backup (see `isBackupSettingExcluded`): they describe this device.
library;

import '../../library/settings_store.dart';
import 'search_source.dart';
import 'source_searcher.dart';

/// Every search setting key starts with this; the backup leaves them out.
const String searchSettingKeyPrefix = 'search.';

/// The key of the "Save search history" switch. The row exists only while the
/// switch is off (`false`); a missing row means on.
const String historyEnabledSettingKey = 'search.history.enabled';

/// The key of the "Include in search" choice for [pluginId]. The row exists
/// only while the plugin is switched off (`false`); a missing row means on.
String includeInSearchSettingKey(String pluginId) => 'search.include.$pluginId';

const String _includePrefix = 'search.include.';

/// The user's "Include in search" choices, loaded once so the coordinator's
/// synchronous candidate callback can read them.
///
/// Default (spec): a plugin is included unless the user switched it off.
/// Storing only the "off" rows keeps the store small and means a removed
/// plugin leaves nothing behind once [forgetPlugin] ran.
final class SearchPreferences {
  SearchPreferences._(this._settings, this._excluded);

  /// Reads the stored choices from [settings].
  static Future<SearchPreferences> load(SettingsStore settings) async {
    final all = await settings.readAll();
    return SearchPreferences._(settings, {
      for (final e in all.entries)
        if (e.key.startsWith(_includePrefix) && e.value == 'false')
          e.key.substring(_includePrefix.length),
    });
  }

  final SettingsStore _settings;
  final Set<String> _excluded;

  /// Whether [pluginId] takes part in search (true unless switched off).
  bool isIncluded(String pluginId) => !_excluded.contains(pluginId);

  /// The ids of the plugins the user switched off.
  Set<String> get excludedPluginIds => Set.unmodifiable(_excluded);

  /// Switches "Include in search" for [pluginId] and persists it.
  Future<void> setIncluded(String pluginId, bool included) async {
    final key = includeInSearchSettingKey(pluginId);
    if (included) {
      await _settings.remove(key);
      _excluded.remove(pluginId);
    } else {
      await _settings.setBool(key, false);
      _excluded.add(pluginId);
    }
  }

  /// Drops the choice of a removed plugin so a later install of the same id
  /// starts included. The plugin remover calls this with the plugin's id.
  Future<void> forgetPlugin(String pluginId) => setIncluded(pluginId, true);
}

/// [candidates] with each plugin's `includedInSearch` taken from [prefs]. The
/// library candidate is returned as it is. An excluded plugin is then not
/// eligible, so the coordinator never calls it and gives it no section.
List<SearchCandidate> applyIncludePreferences(
  Iterable<SearchCandidate> candidates,
  SearchPreferences prefs,
) => [
  for (final c in candidates)
    if (c.searcher.source.kind == SearchSourceKind.library)
      c
    else
      SearchCandidate.plugin(
        c.searcher,
        enabled: c.enabled,
        capabilities: c.capabilities,
        revision: c.revision,
        includedInSearch:
            c.includedInSearch && prefs.isIncluded(c.searcher.source.pluginId),
      ),
];
