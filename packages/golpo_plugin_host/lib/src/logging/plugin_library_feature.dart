/// The `plugin` library feature: the plugin host's tables in the library
/// database (design D-storage: "Drift tables in the app database, every row
/// keyed by plugin id").
library;

import 'package:golpo_core/golpo_core.dart';

/// The feature id; every plugin table is named `plugin_<name>`.
const String pluginFeatureId = 'plugin';

/// Name of the step that creates `plugin_logs` (feature version 1).
const String pluginLogsStepName = 'plugin_m0001_logs';

/// Name of the step that creates `plugin_kv` (feature version 2), the
/// store behind `host.storage` (`PluginStorageService`).
const String pluginKvStepName = 'plugin_m0002_kv';

/// The plugin host's library feature. Register it before opening the library
/// database:
///
/// ```dart
/// final registry = LibraryFeatureRegistry()..register(pluginLibraryFeature());
/// ```
///
/// **Tables.** Version 1 creates `plugin_logs` for the log store
/// (`PluginLogStore`); version 2 creates `plugin_kv` for `host.storage`
/// (`PluginStorageService`). Later plugin tables (`plugin_kv`, `plugin_settings`,
/// ...) join this feature as further versions, never as a second feature,
/// because the `plugin_` prefix belongs to feature id `plugin`.
///
/// **Backup.** No backup section is registered, so the library backup never
/// contains plugin logs: they can hold sensitive text even after redaction,
/// and they leave the device only through the user's explicit log export.
///
/// **Books.** Logs reference no book, so there is no `bookTables` entry.
LibraryFeature pluginLibraryFeature() => LibraryFeature(
  id: pluginFeatureId,
  tables: const ['plugin_logs', 'plugin_kv'],
  steps: [
    LibraryMigrationStep(
      toVersion: 1,
      name: pluginLogsStepName,
      apply: (db) async {
        // AUTOINCREMENT keeps ids monotonic even after the oldest rows are
        // evicted, so a paging cursor never meets a reused id.
        await db.execute(
          'CREATE TABLE plugin_logs ('
          'id INTEGER PRIMARY KEY AUTOINCREMENT, '
          'plugin_id TEXT NOT NULL, '
          'time_us INTEGER NOT NULL, '
          'level TEXT NOT NULL, '
          'message TEXT NOT NULL, '
          'fields TEXT, '
          'call_id INTEGER, '
          'entry_point TEXT, '
          'from_host INTEGER NOT NULL DEFAULT 0, '
          'size_bytes INTEGER NOT NULL)',
        );
        await db.execute(
          'CREATE INDEX plugin_logs_by_plugin ON plugin_logs (plugin_id, id)',
        );
      },
    ),
    LibraryMigrationStep(
      toVersion: 2,
      name: pluginKvStepName,
      apply: (db) => db.execute(
        // BINARY collation: keys are case-sensitive and compared exactly.
        // size_bytes is the entry's quota cost (see `PluginStorageService`).
        'CREATE TABLE plugin_kv ('
        'plugin_id TEXT NOT NULL, '
        'key TEXT NOT NULL, '
        'value TEXT NOT NULL, '
        'size_bytes INTEGER NOT NULL, '
        'PRIMARY KEY (plugin_id, key)) WITHOUT ROWID',
      ),
    ),
  ],
);
