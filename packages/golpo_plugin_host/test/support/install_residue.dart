/// "No residue" assertions for install tests (task 5.4; reusable by the
/// update, removal, bundled and source tasks).
///
/// [InstallState.capture] records everything an install could leave behind:
/// every entry under the installer root (type, size and SHA-256 of files,
/// link targets) and every row of every `plugin_*` table. Compare a capture
/// taken before an install with one taken after a cancelled or refused
/// install: they must be equal ([expectNoResidue]). [expectNoTraceOf]
/// checks the absolute form for one plugin id.
library;

import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import 'package_archive.dart' show sha256Hex;

/// A snapshot of an installer root and the plugin tables.
final class InstallState {
  InstallState._(this.entries, this.rows);

  /// Relative path (with `/`) -> description of the entry.
  final Map<String, String> entries;

  /// Table -> rows, each row rendered as text, sorted.
  final Map<String, List<String>> rows;

  /// Captures [root] (recursively, links not followed) and every
  /// `plugin_*` table of [db].
  static Future<InstallState> capture(
    Directory root,
    LibraryDatabase db,
  ) async {
    final entries = <String, String>{};
    final base = root.resolveSymbolicLinksSync();
    if (Directory(base).existsSync()) {
      for (final e in Directory(
        base,
      ).listSync(recursive: true, followLinks: false)) {
        final rel = e.path
            .substring(base.length + 1)
            .replaceAll(Platform.pathSeparator, '/');
        entries[rel] = switch (e) {
          Link() => 'link -> ${e.targetSync()}',
          File() => 'file ${sha256Hex(e.readAsBytesSync())}',
          _ => 'dir',
        };
      }
    }
    final rows = <String, List<String>>{};
    final tables = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name LIKE 'plugin\\_%' ESCAPE '\\' ORDER BY name",
        )
        .get();
    for (final t in tables) {
      final name = t.read<String>('name');
      final data = await db.customSelect('SELECT * FROM "$name"').get();
      rows[name] = [for (final r in data) r.data.toString()]..sort();
    }
    return InstallState._(entries, rows);
  }

  @override
  String toString() => 'InstallState(entries: $entries, rows: $rows)';
}

/// Asserts that [root] and [db] are exactly as in [before], apart from the
/// installer's own empty `staging/` and `plugins/` directories, which may
/// have been created.
Future<void> expectNoResidue(
  Directory root,
  LibraryDatabase db,
  InstallState before,
) async {
  final after = await InstallState.capture(root, db);
  final entries = Map.of(after.entries);
  for (final own in const ['staging', 'plugins']) {
    if (!before.entries.containsKey(own) && entries[own] == 'dir') {
      entries.remove(own);
    }
  }
  expect(entries, before.entries, reason: 'files left behind');
  expect(after.rows, before.rows, reason: 'rows left behind');
}

/// The `plugin_*` tables that have a `plugin_id` column, sorted (what a
/// removal must clear one plugin's rows from; task 5.9 compares it with the
/// tables its test seeds, so a new table cannot be forgotten).
Future<List<String>> pluginIdTables(LibraryDatabase db) async {
  final tables = await db
      .customSelect(
        "SELECT name FROM sqlite_master WHERE type = 'table' "
        "AND name LIKE 'plugin\\_%' ESCAPE '\\' ORDER BY name",
      )
      .get();
  final keyed = <String>[];
  for (final t in tables) {
    final name = t.read<String>('name');
    final n = await db
        .customSelect(
          'SELECT COUNT(*) AS n FROM pragma_table_info(?) '
          "WHERE name = 'plugin_id'",
          variables: [Variable<String>(name)],
        )
        .getSingle();
    if (n.read<int>('n') > 0) keyed.add(name);
  }
  return keyed;
}

/// Asserts that nothing exists for [pluginId]: no `plugins/<id>` entry (in
/// any letter case), no `removals/<id>` marker, nothing in `staging/`, and
/// no row with that plugin id in any `plugin_*` table except the
/// [retained] ones (removal keeps a bundled plugin's seeding marker, so it
/// stays removed).
Future<void> expectNoTraceOf(
  Directory root,
  LibraryDatabase db,
  String pluginId, {
  Set<String> retained = const {},
}) async {
  final state = await InstallState.capture(root, db);
  final lower = 'plugins/${pluginId.toLowerCase()}';
  expect(
    state.entries.keys.where(
      (p) =>
          p.toLowerCase() == lower ||
          p.toLowerCase().startsWith('$lower/') ||
          p.toLowerCase() == 'removals/${pluginId.toLowerCase()}' ||
          p.startsWith('staging/'),
    ),
    isEmpty,
    reason: 'files or a pending-removal marker of $pluginId left behind',
  );
  final tables = await db
      .customSelect(
        "SELECT name FROM sqlite_master WHERE type = 'table' "
        "AND name LIKE 'plugin\\_%' ESCAPE '\\'",
      )
      .get();
  for (final t in tables) {
    final name = t.read<String>('name');
    // Tables not keyed by plugin (the revocation list state) hold nothing of
    // one plugin.
    final keyed = await db
        .customSelect(
          'SELECT COUNT(*) AS n FROM pragma_table_info(?) '
          "WHERE name = 'plugin_id'",
          variables: [Variable<String>(name)],
        )
        .getSingle();
    if (keyed.read<int>('n') == 0 || retained.contains(name)) continue;
    final n = await db
        .customSelect(
          'SELECT COUNT(*) AS n FROM "$name" WHERE plugin_id = ?',
          variables: [Variable<String>(pluginId)],
        )
        .getSingle();
    expect(n.read<int>('n'), 0, reason: 'rows of $pluginId left in $name');
  }
}
