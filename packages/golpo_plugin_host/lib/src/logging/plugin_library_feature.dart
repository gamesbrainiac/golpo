/// The `plugin` library feature: the plugin host's tables in the library
/// database (design D-storage: "Drift tables in the app database, every row
/// keyed by plugin id").
library;

import 'package:golpo_core/golpo_core.dart';

import '../enrichment/book_metadata_store.dart'
    show createPluginBookMetadataTableSql, pluginBookMetadataVersion;
import '../gateway/credit_ledger.dart'
    show createCreditAlertsTableSql, createCreditLedgerTableSql;
import '../gateway/library_account_cache.dart'
    show createPluginAccountCacheTableSql, pluginAccountCacheVersion;
import '../install/bundled_plugins.dart' show createBundledSeededTableSql;
import '../install/installed_plugins.dart'
    show
        addSourceUnpackedColumnSql,
        addUpdateChecksColumnSql,
        createPluginInstallsTableSql;
import '../install/update_check_store.dart'
    show createPluginUpdateChecksTableSql;
import '../runtime/library_suspension_store.dart'
    show createPluginSuspensionsTableSql, pluginSuspensionsVersion;
import '../services/library_plugin_settings_store.dart'
    show createPluginSettingsTableSql;
import '../trust/plugin_locks.dart' show addRevocationLockColumnsSql;
import '../trust/revocation_service.dart' show createRevocationStateTableSql;
import '../trust/trust_store.dart' show createKeyPinsTableSql;

/// The feature id; every plugin table is named `plugin_<name>`.
const String pluginFeatureId = 'plugin';

/// Name of the step that creates `plugin_logs` (feature version 1).
const String pluginLogsStepName = 'plugin_m0001_logs';

/// Name of the step that creates `plugin_kv` (feature version 2), the
/// store behind `host.storage` (`PluginStorageService`).
const String pluginKvStepName = 'plugin_m0002_kv';

/// Name of the step that creates `plugin_key_pins` (feature version 3), the
/// per-plugin publisher key pins of the trust store (`TrustStore`).
const String pluginKeyPinsStepName = 'plugin_m0003_key_pins';

/// Name of the step that creates `plugin_cookies` (feature version 4), the
/// store behind the per-plugin cookie jar (`PluginCookieJar`).
const String pluginCookiesStepName = 'plugin_m0004_cookies';

/// Name of the step that creates `plugin_installs` (feature version 5), the
/// installed-plugin records written by the installer (`PluginInstaller`).
const String pluginInstallsStepName = 'plugin_m0005_installs';

/// Name of the step that creates `plugin_revocation_state` (feature version
/// 6), the last verified revocation list (`RevocationService`).
const String pluginRevocationStepName = 'plugin_m0006_revocation';

/// The feature version whose step creates `plugin_revocation_state`.
const int pluginRevocationVersion = 6;

/// Name of the step that creates `plugin_bundled_seeded` (feature version
/// 7), the per-plugin marker that a bundled plugin was seeded
/// (`BundledSeedStore`).
const String pluginBundledSeededStepName = 'plugin_m0007_bundled_seeded';

/// The feature version whose step creates `plugin_bundled_seeded`.
const int pluginBundledSeededVersion = 7;

/// Name of the step that adds the revocation lock columns to
/// `plugin_installs` (feature version 8), the persisted locks of
/// `RevocationPolicy`.
const String pluginRevocationLocksStepName = 'plugin_m0008_revocation_locks';

/// The feature version whose step adds the revocation lock columns.
const int pluginRevocationLocksVersion = 8;

/// Name of the step that creates `plugin_credit_ledger` and
/// `plugin_credit_alerts` (feature version 9), the state and alerts of the
/// credit ledger (`LibraryCreditLedgerStore`, design D16).
const String pluginCreditLedgerStepName = 'plugin_m0009_credit_ledger';

/// The feature version whose step creates the credit ledger tables.
const int pluginCreditLedgerVersion = 9;

/// Name of the step that creates `plugin_settings` (feature version 10), the
/// user's setting values (`LibraryPluginSettingsStore`).
const String pluginSettingsStepName = 'plugin_m0010_settings';

/// The feature version whose step creates `plugin_settings`.
const int pluginSettingsVersion = 10;

/// Name of the step that creates `plugin_suspensions` (feature version 11),
/// the suspensions that survive a restart (`LibrarySuspensionStore`).
const String pluginSuspensionsStepName = 'plugin_m0011_suspensions';

/// Name of the step that creates `plugin_account_cache` (feature version 12),
/// the last known account summaries (`LibraryPluginAccountCache`).
const String pluginAccountCacheStepName = 'plugin_m0012_account_cache';

/// Name of the step that creates `plugin_book_metadata` (feature version 13),
/// what import-time enrichment found for each book (`BookEnrichmentService`).
const String pluginBookMetadataStepName = 'plugin_m0013_book_metadata';

/// Name of the step that adds `update_checks` to `plugin_installs` (feature
/// version 14), the per-plugin "Check for updates" flag (task 5.17).
const String pluginUpdateChecksStepName = 'plugin_m0014_update_checks';

/// The feature version whose step adds the update-check flag.
const int pluginUpdateChecksVersion = 14;

/// Name of the step that creates `plugin_update_checks` (feature version
/// 15), the last update check and validators of each link-installed plugin
/// (task 5.18, `UpdateCheckStore`).
const String pluginUpdateCheckLogStepName = 'plugin_m0015_update_check_log';

/// The feature version of that step.
const int pluginUpdateCheckLogVersion = 15;

/// Name of the step that adds `source_unpacked` to `plugin_installs`
/// (feature version 16), whether the plugin came from the unpacked form
/// (task 5.24).
const String pluginSourceUnpackedStepName = 'plugin_m0016_source_unpacked';

/// The feature version of that step.
const int pluginSourceUnpackedVersion = 16;

/// The plugin host's library feature. Register it before opening the library
/// database:
///
/// ```dart
/// final registry = LibraryFeatureRegistry()..register(pluginLibraryFeature());
/// ```
///
/// **Tables.** Version 1 creates `plugin_logs` for the log store
/// (`PluginLogStore`); version 2 creates `plugin_kv` for `host.storage`
/// (`PluginStorageService`); version 3 creates `plugin_key_pins` for the
/// trust store's key pins (`TrustStore`); version 4 creates `plugin_cookies`
/// for the cookie jar (`PluginCookieJar`; cookies are session credentials, so
/// like logs they are not in the library backup); version 5 creates
/// `plugin_installs` for the installer's records (`PluginInstaller`,
/// `InstalledPluginStore`); version 6 creates `plugin_revocation_state` for
/// the last verified revocation list (`RevocationService`); version 7 creates
/// `plugin_bundled_seeded` for the bundled-plugin seeding markers
/// (`BundledSeedStore`); version 8 adds the `revoked_*` lock columns to
/// `plugin_installs` (`PluginLockStore`); version 9 creates
/// `plugin_credit_ledger` and `plugin_credit_alerts` for the credit ledger
/// (`LibraryCreditLedgerStore`); version 14 adds `plugin_installs.update_checks`
/// (`InstalledPluginStore.setUpdateChecks`); version 15 creates
/// `plugin_update_checks` for the update-check throttle and validators
/// (`UpdateCheckStore`). Later plugin
/// tables
/// (`plugin_settings`,
/// ...) join this feature as further versions, never as a second feature,
/// because the `plugin_` prefix belongs to feature id `plugin`.
///
/// **Backup.** No backup section is registered, so the library backup never
/// contains plugin logs: they can hold sensitive text even after redaction,
/// and they leave the device only through the user's explicit log export.
///
/// **Books.** Only `plugin_book_metadata` (version 13) references a book; it
/// is a `bookTables` entry and is removed with the book.
LibraryFeature pluginLibraryFeature() => LibraryFeature(
  id: pluginFeatureId,
  tables: const [
    'plugin_logs',
    'plugin_kv',
    'plugin_key_pins',
    'plugin_cookies',
    'plugin_installs',
    'plugin_revocation_state',
    'plugin_bundled_seeded',
    'plugin_credit_ledger',
    'plugin_credit_alerts',
    'plugin_settings',
    'plugin_suspensions',
    'plugin_account_cache',
    'plugin_book_metadata',
    'plugin_update_checks',
  ],
  bookTables: const {'plugin_book_metadata': 'book_id'},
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
    LibraryMigrationStep(
      toVersion: 3,
      name: pluginKeyPinsStepName,
      apply: (db) => db.execute(createKeyPinsTableSql),
    ),
    LibraryMigrationStep(
      toVersion: 4,
      name: pluginCookiesStepName,
      apply: (db) => db.execute(
        // One row per cookie of one plugin, identified like RFC 6265 does:
        // domain (the host for a host-only cookie), path and name. Times are
        // microseconds since the epoch (UTC). BINARY collation: exact match.
        'CREATE TABLE plugin_cookies ('
        'plugin_id TEXT NOT NULL, '
        'domain TEXT NOT NULL, '
        'path TEXT NOT NULL, '
        'name TEXT NOT NULL, '
        'value TEXT NOT NULL, '
        'host_only INTEGER NOT NULL, '
        'secure INTEGER NOT NULL, '
        'http_only INTEGER NOT NULL, '
        'same_site TEXT, '
        'session INTEGER NOT NULL, '
        'expires_us INTEGER NOT NULL, '
        'created_us INTEGER NOT NULL, '
        'last_access_us INTEGER NOT NULL, '
        'size_bytes INTEGER NOT NULL, '
        'PRIMARY KEY (plugin_id, domain, path, name)) WITHOUT ROWID',
      ),
    ),
    LibraryMigrationStep(
      toVersion: 5,
      name: pluginInstallsStepName,
      apply: (db) => db.execute(createPluginInstallsTableSql),
    ),
    LibraryMigrationStep(
      toVersion: pluginRevocationVersion,
      name: pluginRevocationStepName,
      apply: (db) => db.execute(createRevocationStateTableSql),
    ),
    LibraryMigrationStep(
      toVersion: pluginBundledSeededVersion,
      name: pluginBundledSeededStepName,
      apply: (db) => db.execute(createBundledSeededTableSql),
    ),
    LibraryMigrationStep(
      toVersion: pluginRevocationLocksVersion,
      name: pluginRevocationLocksStepName,
      apply: (db) async {
        for (final sql in addRevocationLockColumnsSql) {
          await db.execute(sql);
        }
      },
    ),
    LibraryMigrationStep(
      toVersion: pluginCreditLedgerVersion,
      name: pluginCreditLedgerStepName,
      apply: (db) async {
        await db.execute(createCreditLedgerTableSql);
        await db.execute(createCreditAlertsTableSql);
      },
    ),
    LibraryMigrationStep(
      toVersion: pluginSettingsVersion,
      name: pluginSettingsStepName,
      apply: (db) => db.execute(createPluginSettingsTableSql),
    ),
    LibraryMigrationStep(
      toVersion: pluginSuspensionsVersion,
      name: pluginSuspensionsStepName,
      apply: (db) => db.execute(createPluginSuspensionsTableSql),
    ),
    LibraryMigrationStep(
      toVersion: pluginAccountCacheVersion,
      name: pluginAccountCacheStepName,
      apply: (db) => db.execute(createPluginAccountCacheTableSql),
    ),
    LibraryMigrationStep(
      toVersion: pluginBookMetadataVersion,
      name: pluginBookMetadataStepName,
      apply: (db) => db.execute(createPluginBookMetadataTableSql),
    ),
    LibraryMigrationStep(
      toVersion: pluginUpdateChecksVersion,
      name: pluginUpdateChecksStepName,
      apply: (db) => db.execute(addUpdateChecksColumnSql),
    ),
    LibraryMigrationStep(
      toVersion: pluginUpdateCheckLogVersion,
      name: pluginUpdateCheckLogStepName,
      apply: (db) => db.execute(createPluginUpdateChecksTableSql),
    ),
    LibraryMigrationStep(
      toVersion: pluginSourceUnpackedVersion,
      name: pluginSourceUnpackedStepName,
      apply: (db) => db.execute(addSourceUnpackedColumnSql),
    ),
  ],
);
