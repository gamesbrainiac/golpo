/// Recent searches (add-search-and-downloads design D4; spec "Recent
/// searches").
///
/// What is stored, and nothing more: the normalised query text and when it was
/// last run. No plugin id, no result, no count, no second timestamp. History
/// stays on the device and is in no backup.
///
/// Judgement calls where the spec is silent (the option that stores less):
/// * a repeat keeps the latest spelling (one row, replaced);
/// * dedupe folds case and whitespace only, not diacritics ("émile" and
///   "emile" are two entries);
/// * turning history off deletes the entries (spec: "existing entries are
///   removed") in the same transaction as the switch, and turning it on again
///   brings nothing back.
library;

import 'package:drift/drift.dart' show UpdateKind, Variable;

import '../../library/db/library_database.dart';
import '../../library/settings_store.dart';
import '../../playback/clock.dart';
import 'query_normalizer.dart';
import 'search_preferences.dart';

/// The most entries kept; recording an eleventh drops the oldest.
const int maxRecentSearches = 10;

/// The dedupe key of [normalized]: lower-cased. (Whitespace is already
/// collapsed by [normalizeQuery].)
String historyFoldKey(String normalized) => normalized.toLowerCase();

/// The user's recent searches, newest first.
abstract interface class SearchHistoryStore {
  /// Records [raw] (normalised first) when history is on and the query passes
  /// the 2-character floor. A repeat replaces the older entry and moves to the
  /// top. Returns whether anything was recorded.
  Future<bool> record(String raw);

  /// The stored queries, most recent first, at most [maxRecentSearches].
  Future<List<String>> list();

  /// Removes the entry matching [query] (case and spaces ignored), if any.
  Future<void> remove(String query);

  /// Removes every entry.
  Future<void> clear();

  /// Whether "Save search history" is on (the default).
  Future<bool> isEnabled();

  /// Turns history on or off. Off also deletes every entry, atomically.
  Future<void> setEnabled(bool enabled);
}

/// [SearchHistoryStore] on the `recent_searches` table and the settings store.
final class DriftSearchHistoryStore implements SearchHistoryStore {
  /// Creates the store; [settings] must be on the same [db] so turning history
  /// off can clear the table in the same transaction.
  DriftSearchHistoryStore(
    this._db, {
    required this.settings,
    required this.clock,
  });

  final LibraryDatabase _db;

  /// The settings store holding the history switch (on the same database).
  final SettingsStore settings;

  /// The time source for last-used stamps.
  final Clock clock;

  @override
  Future<bool> isEnabled() async =>
      await settings.getBool(historyEnabledSettingKey) ?? true;

  @override
  Future<bool> record(String raw) async {
    final query = normalizeQuery(raw);
    if (!isQueryable(query)) return false;
    return _db.transaction(() async {
      if (!await isEnabled()) return false;
      final latest = await _db
          .customSelect('SELECT MAX(last_used) AS m FROM recent_searches')
          .getSingle();
      final newest = latest.read<int?>('m') ?? 0;
      final now = clock.now().toUtc().microsecondsSinceEpoch;
      // Strictly after every stored row, so ties never decide the order.
      final stamp = now > newest ? now : newest + 1;
      await _db.customInsert(
        'INSERT INTO recent_searches (fold_key, query, last_used) '
        'VALUES (?, ?, ?) ON CONFLICT (fold_key) DO UPDATE SET '
        'query = excluded.query, last_used = excluded.last_used',
        variables: [
          Variable.withString(historyFoldKey(query)),
          Variable.withString(query),
          Variable.withInt(stamp),
        ],
      );
      await _db.customStatement(
        'DELETE FROM recent_searches WHERE fold_key NOT IN (SELECT fold_key '
        'FROM recent_searches ORDER BY last_used DESC LIMIT $maxRecentSearches)',
      );
      return true;
    });
  }

  @override
  Future<List<String>> list() async {
    if (!await isEnabled()) return const [];
    final rows = await _db
        .customSelect(
          'SELECT query FROM recent_searches ORDER BY last_used DESC '
          'LIMIT $maxRecentSearches',
        )
        .get();
    return [for (final r in rows) r.read<String>('query')];
  }

  @override
  Future<void> remove(String query) async {
    await _db.customUpdate(
      'DELETE FROM recent_searches WHERE fold_key = ?',
      variables: [Variable.withString(historyFoldKey(normalizeQuery(query)))],
      updates: {_db.recentSearches},
      updateKind: UpdateKind.delete,
    );
  }

  @override
  Future<void> clear() async {
    await _db.customUpdate(
      'DELETE FROM recent_searches',
      updates: {_db.recentSearches},
      updateKind: UpdateKind.delete,
    );
  }

  @override
  Future<void> setEnabled(bool enabled) => _db.transaction(() async {
    if (enabled) {
      await settings.remove(historyEnabledSettingKey);
    } else {
      await clear();
      await settings.setBool(historyEnabledSettingKey, false);
    }
  });
}

/// What an [InMemorySearchHistoryStore] keeps; share one between two stores to
/// model an app restart.
final class InMemorySearchHistoryState {
  /// Entries by fold key, with their text and last-used stamp.
  final Map<String, (String, int)> entries = {};

  /// Whether history is on.
  bool enabled = true;
}

/// A [SearchHistoryStore] in memory, for tests and previews.
final class InMemorySearchHistoryStore implements SearchHistoryStore {
  /// Creates the store, optionally over a shared [state].
  InMemorySearchHistoryStore({
    required this.clock,
    InMemorySearchHistoryState? state,
  }) : _state = state ?? InMemorySearchHistoryState();

  /// The time source for last-used stamps.
  final Clock clock;
  final InMemorySearchHistoryState _state;

  @override
  Future<bool> isEnabled() async => _state.enabled;

  @override
  Future<bool> record(String raw) async {
    final query = normalizeQuery(raw);
    if (!isQueryable(query) || !_state.enabled) return false;
    var newest = 0;
    for (final (_, stamp) in _state.entries.values) {
      if (stamp > newest) newest = stamp;
    }
    final now = clock.now().toUtc().microsecondsSinceEpoch;
    _state.entries[historyFoldKey(query)] = (
      query,
      now > newest ? now : newest + 1,
    );
    final byAge = _sorted();
    for (final key in byAge.skip(maxRecentSearches).toList()) {
      _state.entries.remove(key);
    }
    return true;
  }

  List<String> _sorted() {
    final keys = _state.entries.keys.toList()
      ..sort((a, b) => _state.entries[b]!.$2.compareTo(_state.entries[a]!.$2));
    return keys;
  }

  @override
  Future<List<String>> list() async => _state.enabled
      ? [for (final k in _sorted()) _state.entries[k]!.$1]
      : const [];

  @override
  Future<void> remove(String query) async =>
      _state.entries.remove(historyFoldKey(normalizeQuery(query)));

  @override
  Future<void> clear() async => _state.entries.clear();

  @override
  Future<void> setEnabled(bool enabled) async {
    if (!enabled) _state.entries.clear();
    _state.enabled = enabled;
  }
}
