/// The `plugin_settings` table (feature `plugin`, version
/// [pluginSettingsVersion]) behind [PluginSettingsStore], with the validated
/// write and reset path of the settings UI and a per-plugin change stream
/// (add-plugin-runtime design W4; task 8.1).
library;

import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show Variable;
import 'package:golpo_core/golpo_core.dart';

import 'plugin_settings_service.dart';

/// `CREATE TABLE plugin_settings`: one row per plugin id and setting key; the
/// value is JSON text. BINARY collation: keys are compared exactly.
const String createPluginSettingsTableSql =
    'CREATE TABLE plugin_settings ('
    'plugin_id TEXT NOT NULL, '
    'key TEXT NOT NULL, '
    'value TEXT NOT NULL, '
    'PRIMARY KEY (plugin_id, key)) WITHOUT ROWID';

/// A refused write: the key is not declared by the plugin's manifest, or the
/// value does not fit the declared type or options.
final class PluginSettingRejected implements Exception {
  const PluginSettingRejected(this.pluginId, this.key, this.reason);

  final String pluginId;
  final String key;

  /// A short English reason, never containing the value.
  final String reason;

  @override
  String toString() => 'PluginSettingRejected($pluginId, $key): $reason';
}

/// The [PluginSettingsStore] in the library database.
///
/// Reads return the stored values as they are (the settings service checks
/// them against the declaration). [set] refuses undeclared keys and values
/// that do not fit the declared type (`string` up to
/// `ManifestLimits.stringDefaultMaxLength` characters, `boolean`, a safe
/// `integer`, an `enum` value among the options); [reset] deletes the row so
/// the declared default applies again. Every change is announced on
/// [changes] of that plugin.
final class LibraryPluginSettingsStore implements PluginSettingsStore {
  LibraryPluginSettingsStore(this._db, {required this.declarations});

  final LibraryDatabase _db;

  /// The declared settings of each plugin (the installed manifest).
  final PluginSettingsLookup declarations;

  final Map<String, StreamController<void>> _controllers = {};

  /// Emits an event after each change of the settings of [pluginId]
  /// (a write, a reset or a wipe); listeners then re-read.
  Stream<void> changes(String pluginId) =>
      (_controllers[pluginId] ??= StreamController<void>.broadcast()).stream;

  void _announce(String pluginId) {
    // close() empties the map, so a present controller is open.
    _controllers[pluginId]?.add(null);
  }

  @override
  Future<Map<String, Object?>> valuesFor(String pluginId) async {
    final rows = await _db
        .customSelect(
          'SELECT key, value FROM plugin_settings WHERE plugin_id = ?',
          variables: [Variable<String>(pluginId)],
        )
        .get();
    final out = <String, Object?>{};
    for (final r in rows) {
      try {
        out[r.read<String>('key')] = jsonDecode(r.read<String>('value'));
      } on FormatException {
        // An unreadable value is ignored: the declared default applies.
      }
    }
    return Map.unmodifiable(out);
  }

  /// Stores [value] as the user's value of [key] for [pluginId].
  ///
  /// Throws [PluginSettingRejected] when [key] is not declared or [value]
  /// does not fit the declaration; nothing is written then.
  Future<void> set(String pluginId, String key, Object? value) async {
    final field = _field(pluginId, key);
    final problem = _problem(field, value);
    if (problem != null) throw PluginSettingRejected(pluginId, key, problem);
    await _db.customInsert(
      'INSERT OR REPLACE INTO plugin_settings (plugin_id, key, value) '
      'VALUES (?, ?, ?)',
      variables: [
        Variable<String>(pluginId),
        Variable<String>(key),
        Variable<String>(jsonEncode(value)),
      ],
      updates: const {},
    );
    _announce(pluginId);
  }

  /// Removes the user's value of [key] for [pluginId], so the declared
  /// default applies. Throws [PluginSettingRejected] for an undeclared key.
  Future<void> reset(String pluginId, String key) async {
    _field(pluginId, key);
    await _db.customUpdate(
      'DELETE FROM plugin_settings WHERE plugin_id = ? AND key = ?',
      variables: [Variable<String>(pluginId), Variable<String>(key)],
      updates: const {},
    );
    _announce(pluginId);
  }

  /// Deletes the stored rows of [keys] for [pluginId], declared or not (an
  /// update that retypes a setting to `secret` must not leave the old
  /// ordinary value behind).
  Future<void> deleteKeys(String pluginId, Iterable<String> keys) async {
    for (final key in keys) {
      await _db.customUpdate(
        'DELETE FROM plugin_settings WHERE plugin_id = ? AND key = ?',
        variables: [Variable<String>(pluginId), Variable<String>(key)],
        updates: const {},
      );
    }
    _announce(pluginId);
  }

  @override
  Future<void> deleteForPlugin(String pluginId) async {
    await _db.customUpdate(
      'DELETE FROM plugin_settings WHERE plugin_id = ?',
      variables: [Variable<String>(pluginId)],
      updates: const {},
    );
    _announce(pluginId);
  }

  /// Closes the change streams.
  Future<void> close() async {
    for (final c in _controllers.values) {
      await c.close();
    }
    _controllers.clear();
  }

  SettingField _field(String pluginId, String key) {
    for (final f in declarations(pluginId) ?? const <SettingField>[]) {
      if (f.key == key) return f;
    }
    throw PluginSettingRejected(pluginId, key, 'the setting is not declared');
  }
}

String? _problem(SettingField field, Object? value) => switch (field.type) {
  SettingType.string =>
    value is! String
        ? 'the value must be a string'
        : value.runes.length > ManifestLimits.stringDefaultMaxLength
        ? 'the value is too long'
        : null,
  SettingType.boolean => value is bool ? null : 'the value must be a boolean',
  SettingType.integer =>
    value is! int
        ? 'the value must be an integer'
        : value.abs() > ManifestLimits.maxSafeInteger
        ? 'the value is out of range'
        : null,
  SettingType.enumeration =>
    value is String && field.options.any((o) => o.value == value)
        ? null
        : 'the value is not one of the options',
  // A secret never goes into `plugin_settings` (add-librivox-debrid D1).
  SettingType.secret => 'a secret is not kept with ordinary settings',
};
