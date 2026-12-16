/// The `plugin_suspensions` table (feature `plugin`, version
/// [pluginSuspensionsVersion]) behind [SuspensionStore]: suspension reasons
/// that survive an app restart (add-plugin-runtime design W4; task 8.2).
library;

import 'package:drift/drift.dart' show Variable;
import 'package:golpo_core/golpo_core.dart';

import 'plugin_scheduler.dart';
import 'runtime_errors.dart';

/// `CREATE TABLE plugin_suspensions`: at most one suspension per plugin; the
/// reason is its wire name, the time is microseconds since the epoch (UTC).
const String createPluginSuspensionsTableSql =
    'CREATE TABLE plugin_suspensions ('
    'plugin_id TEXT NOT NULL PRIMARY KEY, '
    'reason TEXT NOT NULL, '
    'since_us INTEGER NOT NULL'
    ') WITHOUT ROWID';

/// The [SuspensionStore] in the library database. Only reasons that survive a
/// restart are stored; a row with a reason this build does not know reads as
/// no suspension.
final class LibrarySuspensionStore implements SuspensionStore {
  LibrarySuspensionStore(this._db);

  final LibraryDatabase _db;

  @override
  Future<PluginSuspension?> read(String pluginId) async {
    final rows = await _db
        .customSelect(
          'SELECT reason, since_us FROM plugin_suspensions '
          'WHERE plugin_id = ?',
          variables: [Variable<String>(pluginId)],
        )
        .get();
    if (rows.isEmpty) return null;
    final name = rows.single.read<String>('reason');
    for (final reason in SuspensionReason.values) {
      if (reason.survivesRestart && reason.wireName == name) {
        return PluginSuspension(
          pluginId: pluginId,
          reason: reason,
          since: DateTime.fromMicrosecondsSinceEpoch(
            rows.single.read<int>('since_us'),
            isUtc: true,
          ),
        );
      }
    }
    return null;
  }

  @override
  Future<void> write(PluginSuspension suspension) => _db.customInsert(
    'INSERT OR REPLACE INTO plugin_suspensions '
    '(plugin_id, reason, since_us) VALUES (?, ?, ?)',
    variables: [
      Variable<String>(suspension.pluginId),
      Variable<String>(suspension.reason.wireName),
      Variable<int>(suspension.since.toUtc().microsecondsSinceEpoch),
    ],
    updates: const {},
  );

  @override
  Future<void> remove(String pluginId) async {
    await _db.customUpdate(
      'DELETE FROM plugin_suspensions WHERE plugin_id = ?',
      variables: [Variable<String>(pluginId)],
      updates: const {},
    );
  }
}

/// The feature version whose step creates `plugin_suspensions`.
const int pluginSuspensionsVersion = 11;
