/// The `plugin_account_cache` table (feature `plugin`, version
/// [pluginAccountCacheVersion]) behind [PluginAccountCache]: the last known
/// account summary of each plugin and its time (add-plugin-runtime design W4;
/// task 8.2).
library;

import 'package:drift/drift.dart' show Variable;
import 'package:golpo_core/golpo_core.dart';

import 'account_service.dart';

/// The feature version whose step creates `plugin_account_cache`.
const int pluginAccountCacheVersion = 12;

/// `CREATE TABLE plugin_account_cache`: one row per plugin. `signed_in` is
/// null when no summary is kept (signed out by the user); `updated_us` is
/// microseconds since the epoch (UTC), null while the state is unknown.
const String createPluginAccountCacheTableSql =
    'CREATE TABLE plugin_account_cache ('
    'plugin_id TEXT NOT NULL PRIMARY KEY, '
    'state TEXT NOT NULL, '
    'signed_in INTEGER, '
    'display_name TEXT, '
    'credit_balance INTEGER, '
    'owned_count INTEGER, '
    'updated_us INTEGER'
    ') WITHOUT ROWID';

/// The [PluginAccountCache] in the library database.
final class LibraryPluginAccountCache implements PluginAccountCache {
  LibraryPluginAccountCache(this._db);

  final LibraryDatabase _db;

  @override
  Future<PluginAccountSnapshot?> load(String pluginId) async {
    final rows = await _db
        .customSelect(
          'SELECT state, signed_in, display_name, credit_balance, '
          'owned_count, updated_us FROM plugin_account_cache '
          'WHERE plugin_id = ?',
          variables: [Variable<String>(pluginId)],
        )
        .get();
    if (rows.isEmpty) return null;
    final r = rows.single;
    final name = r.read<String>('state');
    final state = PluginAccountState.values.where((s) => s.name == name);
    if (state.isEmpty) return null;
    final signedIn = r.readNullable<int>('signed_in');
    final updated = r.readNullable<int>('updated_us');
    return PluginAccountSnapshot(
      state: state.single,
      summary: signedIn == null
          ? null
          : PluginAccountSummary(
              signedIn: signedIn != 0,
              displayName: r.readNullable<String>('display_name'),
              creditBalance: r.readNullable<int>('credit_balance'),
              ownedCount: r.readNullable<int>('owned_count'),
            ),
      updatedAt: updated == null
          ? null
          : DateTime.fromMicrosecondsSinceEpoch(updated, isUtc: true),
    );
  }

  @override
  Future<void> save(String pluginId, PluginAccountSnapshot snapshot) {
    final summary = snapshot.summary;
    return _db.customInsert(
      'INSERT OR REPLACE INTO plugin_account_cache (plugin_id, state, '
      'signed_in, display_name, credit_balance, owned_count, updated_us) '
      'VALUES (?, ?, ?, ?, ?, ?, ?)',
      variables: [
        Variable<String>(pluginId),
        Variable<String>(snapshot.state.name),
        Variable<int>(summary == null ? null : (summary.signedIn ? 1 : 0)),
        Variable<String>(summary?.displayName),
        Variable<int>(summary?.creditBalance),
        Variable<int>(summary?.ownedCount),
        Variable<int>(snapshot.updatedAt?.toUtc().microsecondsSinceEpoch),
      ],
      updates: const {},
    );
  }

  @override
  Future<void> remove(String pluginId) async {
    await _db.customUpdate(
      'DELETE FROM plugin_account_cache WHERE plugin_id = ?',
      variables: [Variable<String>(pluginId)],
      updates: const {},
    );
  }
}
