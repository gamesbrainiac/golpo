/// What plugins answered in the last minutes, so the same search is shown
/// again without asking them (pure Dart).
library;

import '../../playback/clock.dart';
import 'search_result_vm.dart';

/// How long an answer is shown again without asking the plugin.
const Duration searchMemoryAge = Duration(minutes: 10);

/// Most sections remembered (one query of one source each).
const int searchMemorySections = 40;

/// Most rows remembered over all sections; the oldest sections go first.
const int searchMemoryRows = 2000;

/// What an answer belongs to: the normalised query, the source and the
/// revision (version) of the plugin that gave it.
typedef SearchMemoryKey = ({String query, String sourceId, String revision});

/// The state of a plugin's account and settings when a call started (see
/// [SearchMemory.stampOf]).
typedef SearchMemoryStamp = ({int all, int plugin});

/// The rows of one section with every page loaded so far.
final class RememberedSection {
  RememberedSection(
    List<SearchResultVm> rows, {
    this.nextPage,
    Set<String> usedPages = const {},
  }) : rows = List.unmodifiable(rows),
       usedPages = Set.unmodifiable(usedPages);

  /// The rows as the plugin gave them, without library hints: those are
  /// worked out again, because the library may have changed.
  final List<SearchResultVm> rows;

  /// The token of the page after [rows], or null on the last page.
  final String? nextPage;

  /// The page tokens met so far (a repeated one ends paging).
  final Set<String> usedPages;
}

/// Remembers finished answers of plugins, and nothing else: no failure, no
/// time-out, no answer that was cancelled. It lives in memory only; nothing
/// here is written to disk or to a log.
///
/// An answer is forgotten after [age], counted from its first page, when the
/// user refreshes ([forget]), when its plugin or the plugin's account or
/// settings change ([forgetPlugin], which also keeps out an answer still on
/// its way), under memory pressure ([clear]) and when there are too many.
final class SearchMemory {
  SearchMemory({
    required this._clock,
    this.age = searchMemoryAge,
    this.maxSections = searchMemorySections,
    this.maxRows = searchMemoryRows,
  });

  final Clock _clock;
  final Duration age;
  final int maxSections;
  final int maxRows;

  /// In the order of last use, oldest first.
  final _entries = <SearchMemoryKey, _Entry>{};
  final _plugins = <String, int>{};
  int _all = 0;

  /// The number of sections remembered now.
  int get length {
    _dropOld();
    return _entries.length;
  }

  /// Taken when a call to [pluginId] starts and given back with its answer.
  SearchMemoryStamp stampOf(String pluginId) =>
      (all: _all, plugin: _plugins[pluginId] ?? 0);

  /// Whether [key] has an answer to show.
  bool holds(SearchMemoryKey key) {
    _dropOld();
    return _entries.containsKey(key);
  }

  /// The answer of [key], or null.
  RememberedSection? recall(SearchMemoryKey key) {
    _dropOld();
    final entry = _entries.remove(key);
    if (entry == null) return null;
    _entries[key] = entry;
    return entry.section;
  }

  /// Remembers the first page of [key], unless [pluginId] changed since
  /// [stamp].
  void remember(
    SearchMemoryKey key,
    String pluginId,
    RememberedSection section,
    SearchMemoryStamp stamp,
  ) => _put(key, pluginId, section, stamp, _clock.now());

  /// Replaces [key] by the same answer with one page more. Its age stays, and
  /// one that was forgotten meanwhile stays forgotten.
  void extend(
    SearchMemoryKey key,
    String pluginId,
    RememberedSection section,
    SearchMemoryStamp stamp,
  ) {
    _dropOld();
    final entry = _entries[key];
    if (entry != null) _put(key, pluginId, section, stamp, entry.at);
  }

  void _put(
    SearchMemoryKey key,
    String pluginId,
    RememberedSection section,
    SearchMemoryStamp stamp,
    DateTime at,
  ) {
    if (stamp != stampOf(pluginId)) return;
    _entries.remove(key);
    _entries[key] = _Entry(pluginId, section, at);
    _dropOld();
    var rows = 0;
    for (final e in _entries.values) {
      rows += e.section.rows.length;
    }
    while (_entries.length > maxSections || rows > maxRows) {
      rows -= _entries.remove(_entries.keys.first)!.section.rows.length;
    }
  }

  /// Forgets one answer (the user asked for a fresh one).
  void forget(SearchMemoryKey key) => _entries.remove(key);

  /// Forgets every answer of [pluginId] and keeps out those on their way.
  void forgetPlugin(String pluginId) {
    _plugins[pluginId] = (_plugins[pluginId] ?? 0) + 1;
    _entries.removeWhere((_, e) => e.pluginId == pluginId);
  }

  /// Forgets everything (memory pressure).
  void clear() {
    _all++;
    _entries.clear();
  }

  void _dropOld() {
    final now = _clock.now();
    _entries.removeWhere((_, e) => now.difference(e.at) >= age);
  }
}

final class _Entry {
  const _Entry(this.pluginId, this.section, this.at);

  final String pluginId;
  final RememberedSection section;

  /// When the first page arrived.
  final DateTime at;
}
