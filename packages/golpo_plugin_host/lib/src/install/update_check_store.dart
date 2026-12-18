/// What the host remembers between update checks of one plugin (task 5.18 of
/// add-plugin-runtime; design D14): when the plugin was last checked, so the
/// daily throttle survives a restart, and the validators (`ETag`,
/// `Last-Modified`) of the last answer that left the plugin up to date, so
/// the next request can be conditional.
///
/// The table `plugin_update_checks` is created by feature version 15 of
/// `pluginLibraryFeature`. A row belongs to an installed plugin id; removal
/// deletes it with the install row, and a row whose plugin is gone is never
/// read.
library;

import 'package:drift/drift.dart';
import 'package:golpo_core/golpo_core.dart';

import '../policy.dart';

/// The table of the last update check of each plugin.
const String pluginUpdateChecksTable = 'plugin_update_checks';

/// SQL of feature version 15. `checked_at_us` is microseconds since the
/// epoch (UTC) of the last request made to the update source. `for_version`
/// is the installed version the validators belong to: after an update they
/// do not apply any more.
const String createPluginUpdateChecksTableSql =
    'CREATE TABLE plugin_update_checks ('
    'plugin_id TEXT NOT NULL PRIMARY KEY, '
    'checked_at_us INTEGER NOT NULL, '
    'for_version TEXT, '
    'etag TEXT, '
    'last_modified TEXT'
    ') WITHOUT ROWID';

/// The last update check of one plugin.
final class UpdateCheckRecord {
  const UpdateCheckRecord({
    required this.checkedAt,
    this.forVersion,
    this.etag,
    this.lastModified,
  });

  /// When the update source was last asked.
  final DateTime checkedAt;

  /// The installed version [etag] and [lastModified] were recorded for.
  final String? forVersion;

  /// The `ETag` of the last answer that left the plugin up to date.
  final String? etag;

  /// The `Last-Modified` of that answer.
  final String? lastModified;
}

/// [value] if it can be sent back as a request header value: not empty,
/// at most [updateValidatorMaxChars] long, printable ASCII only (no control
/// characters, so it can never split a header).
String? usableValidator(String? value) {
  if (value == null) return null;
  final text = value.trim();
  if (text.isEmpty || text.length > updateValidatorMaxChars) return null;
  for (final unit in text.codeUnits) {
    if (unit < 0x20 || unit > 0x7E) return null;
  }
  return text;
}

/// Reads and writes `plugin_update_checks`.
final class UpdateCheckStore {
  UpdateCheckStore(this._db);

  final LibraryDatabase _db;

  /// The record of [pluginId], or null when it was never checked.
  Future<UpdateCheckRecord?> read(String pluginId) async {
    final rows = await _db
        .customSelect(
          'SELECT checked_at_us, for_version, etag, last_modified '
          'FROM $pluginUpdateChecksTable WHERE plugin_id = ?',
          variables: [Variable<String>(pluginId)],
        )
        .get();
    if (rows.isEmpty) return null;
    final row = rows.single.data;
    final at = row['checked_at_us'];
    if (at is! int) return null;
    return UpdateCheckRecord(
      checkedAt: DateTime.fromMicrosecondsSinceEpoch(at, isUtc: true),
      forVersion: row['for_version'] as String?,
      etag: usableValidator(row['etag'] as String?),
      lastModified: usableValidator(row['last_modified'] as String?),
    );
  }

  /// Replaces the record of [pluginId].
  Future<void> save(
    String pluginId, {
    required DateTime checkedAt,
    String? forVersion,
    String? etag,
    String? lastModified,
  }) => _db.customInsert(
    'INSERT OR REPLACE INTO $pluginUpdateChecksTable '
    '(plugin_id, checked_at_us, for_version, etag, last_modified) '
    'VALUES (?, ?, ?, ?, ?)',
    variables: [
      Variable<String>(pluginId),
      Variable<int>(checkedAt.toUtc().microsecondsSinceEpoch),
      Variable<String>(forVersion),
      Variable<String>(usableValidator(etag)),
      Variable<String>(usableValidator(lastModified)),
    ],
  );
}
