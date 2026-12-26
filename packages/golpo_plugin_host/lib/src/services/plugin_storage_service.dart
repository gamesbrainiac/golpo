/// `host.storage` (task 3.6 of add-plugin-runtime; plugin-host-api spec,
/// "Private key-value storage"): a private key-value store per plugin over
/// the `plugin_kv` table of the library database.
///
/// **Keys** are strings of 1 to [maxStorageKeyChars] UTF-16 code units (the
/// length JavaScript's `key.length` reports, so a plugin that checks its own
/// keys against 256 agrees with the host), with no NUL and no lone
/// surrogate. They are case-sensitive and stored exactly as given.
///
/// **Values** are any JSON value (null, booleans, numbers, strings, arrays
/// and objects nested at most `maxPluginValueDepth` deep; non-finite numbers
/// and anything else are refused). A value is stored as compact JSON text
/// and `get` decodes it afresh, so callers never share state. Strings (and
/// object keys) with a lone surrogate are refused.
///
/// **Quota** (see `pluginStorageQuotaBytes`): per plugin, the sum over its
/// entries of UTF-8 bytes of key + UTF-8 bytes of the JSON text +
/// `storageEntryOverheadBytes`. [set] checks it in the same transaction as
/// the write, so concurrent sets cannot exceed it, and a refused set changes
/// nothing. At most `maxStorageEntries` entries per plugin.
///
/// **Errors** are [HostCallError]s: `plugin-fault` with reason
/// `invalid-argument` (bad call shape, key or value), `storage-quota`, or
/// `host-error` (the database failed; the message is generic). No value or
/// key text appears in any message.
///
/// **Isolation.** The plugin id is always the one of the [HostRequest]
/// (design D6); arguments never name a namespace.
library;

import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:golpo_core/golpo_core.dart';

import '../policy.dart';
import '../runtime/host_bridge.dart';
import '../runtime/host_work.dart';
import 'host_service_router.dart';

/// The key-value store of every plugin.
final class PluginStorageService {
  /// A store on [db], which must have `pluginLibraryFeature` registered
  /// (feature version 2 creates `plugin_kv`).
  PluginStorageService(this._db);

  final LibraryDatabase _db;

  /// The handlers of `storage.get`, `storage.set`, `storage.remove` and
  /// `storage.keys`, for a [HostServiceRouter]. They validate the call's
  /// arguments strictly: the right count and types, nothing else.
  Map<String, HostMemberHandler> get hostMembers => {
    'storage.get': (r) async {
      final key = _args(r, 1)[0];
      final text = await _read(r.pluginId, key);
      if (text == null) return null;
      return _guard(
        () => text.length <= hostInlineWorkChars
            ? _decode(text)
            : _decodeLarge(r.pluginId, text, r.cancellation),
      );
    },
    'storage.set': (r) async {
      final args = _args(r, 2);
      await set(r.pluginId, args[0], args[1]);
      return null;
    },
    'storage.remove': (r) async {
      await remove(r.pluginId, _args(r, 1)[0]);
      return null;
    },
    'storage.keys': (r) async {
      _args(r, 0);
      return keys(r.pluginId);
    },
  };

  /// The value stored under [key] for [pluginId], a fresh copy, or null.
  Future<Object?> get(String pluginId, Object? key) async {
    final text = await _read(pluginId, key);
    return text == null ? null : _guard(() => _decode(text));
  }

  /// The JSON text stored under [key], or null.
  Future<String?> _read(String pluginId, Object? key) async {
    final k = _checkKey(key);
    return _guard(() async {
      final rows = await _db
          .customSelect(
            'SELECT value FROM plugin_kv WHERE plugin_id = ? AND key = ?',
            variables: [Variable<String>(pluginId), Variable<String>(k)],
          )
          .get();
      if (rows.isEmpty) return null;
      return rows.single.read<String>('value');
    });
  }

  /// Stores [value] under [key]. Throws `storage-quota` when the plugin's
  /// storage would exceed its quota; nothing changes then.
  Future<void> set(String pluginId, Object? key, Object? value) async {
    final k = _checkKey(key);
    final encoded = value is EncodedStorageValue
        ? value
        : EncodedStorageValue(value);
    final json = encoded.json;
    if (json == null) throw _invalid('the value is not a JSON value');
    final size =
        utf8.encode(k).length + encoded.bytes + storageEntryOverheadBytes;
    // Cheap refusal before touching the database.
    if (size > pluginStorageQuotaBytes) throw _quota();
    await _guard(() async {
      await _db.transaction(() async {
        final existing = await _db
            .customSelect(
              'SELECT size_bytes FROM plugin_kv '
              'WHERE plugin_id = ? AND key = ?',
              variables: [Variable<String>(pluginId), Variable<String>(k)],
            )
            .get();
        final total = await _db
            .customSelect(
              'SELECT COUNT(*) AS n, COALESCE(SUM(size_bytes), 0) AS b '
              'FROM plugin_kv WHERE plugin_id = ?',
              variables: [Variable<String>(pluginId)],
            )
            .getSingle();
        final replaced = existing.isEmpty
            ? 0
            : existing.single.read<int>('size_bytes');
        if (existing.isEmpty && total.read<int>('n') >= maxStorageEntries) {
          throw _quota();
        }
        if (total.read<int>('b') - replaced + size > pluginStorageQuotaBytes) {
          throw _quota();
        }
        await _db.customInsert(
          'INSERT OR REPLACE INTO plugin_kv '
          '(plugin_id, key, value, size_bytes) VALUES (?, ?, ?, ?)',
          variables: [
            Variable<String>(pluginId),
            Variable<String>(k),
            Variable<String>(json),
            Variable<int>(size),
          ],
        );
      });
    });
  }

  /// Removes [key]; absent keys are ignored.
  Future<void> remove(String pluginId, Object? key) async {
    final k = _checkKey(key);
    await _guard(
      () => _db.customUpdate(
        'DELETE FROM plugin_kv WHERE plugin_id = ? AND key = ?',
        variables: [Variable<String>(pluginId), Variable<String>(k)],
        updates: const {},
      ),
    );
  }

  /// Every key of [pluginId] in UTF-16 code unit order (at most
  /// `maxStorageEntries`).
  Future<List<String>> keys(String pluginId) => _guard(() async {
    final rows = await _db
        .customSelect(
          'SELECT key FROM plugin_kv WHERE plugin_id = ? LIMIT ?',
          variables: [
            Variable<String>(pluginId),
            const Variable<int>(maxStorageEntries),
          ],
        )
        .get();
    // SQLite orders text by UTF-8 bytes (code point order), which differs
    // from code unit order for supplementary characters.
    return [for (final r in rows) r.read<String>('key')]..sort();
  });

  /// Wipes everything [pluginId] stored (plugin removal); returns how many
  /// entries went. Updates and restarts never call this.
  Future<int> deleteForPlugin(String pluginId) => _guard(
    () => _db.customUpdate(
      'DELETE FROM plugin_kv WHERE plugin_id = ?',
      variables: [Variable<String>(pluginId)],
      updates: const {},
    ),
  );

  /// Bytes [pluginId] currently counts toward its quota.
  Future<int> usedBytes(String pluginId) => _guard(() async {
    final row = await _db
        .customSelect(
          'SELECT COALESCE(SUM(size_bytes), 0) AS b FROM plugin_kv '
          'WHERE plugin_id = ?',
          variables: [Variable<String>(pluginId)],
        )
        .getSingle();
    return row.read<int>('b');
  });
}

HostCallError _invalid(String message) =>
    HostCallError('plugin-fault', message, reason: 'invalid-argument');

HostCallError _quota() => const HostCallError(
  'plugin-fault',
  'the plugin storage quota is exceeded',
  reason: 'storage-quota',
);

List<Object?> _args(HostRequest r, int count) {
  if (r.args.length != count) {
    throw _invalid('${r.member} takes $count argument${count == 1 ? '' : 's'}');
  }
  return r.args;
}

/// Runs [body], turning anything but a [HostCallError] into a generic one.
Future<T> _guard<T>(Future<T> Function() body) async {
  try {
    return await body();
  } on HostCallError {
    rethrow;
  } on Object {
    throw const HostCallError(
      'plugin-fault',
      'the storage service failed',
      reason: 'host-error',
    );
  }
}

String _checkKey(Object? key) {
  if (key is! String) throw _invalid('the key must be a string');
  if (key.isEmpty) throw _invalid('the key must not be empty');
  if (key.length > maxStorageKeyChars) {
    throw _invalid('the key is longer than $maxStorageKeyChars characters');
  }
  if (key.contains('\u0000')) throw _invalid('the key must not contain NUL');
  if (_hasLoneSurrogate(key)) {
    throw _invalid('the key is not well-formed text');
  }
  return key;
}

bool _hasLoneSurrogate(String s) {
  final units = s.codeUnits;
  for (var i = 0; i < units.length; i++) {
    final c = units[i];
    if (c >= 0xD800 && c <= 0xDBFF) {
      if (i + 1 < units.length &&
          units[i + 1] >= 0xDC00 &&
          units[i + 1] <= 0xDFFF) {
        i++;
        continue;
      }
      return true;
    }
    if (c >= 0xDC00 && c <= 0xDFFF) return true;
  }
  return false;
}

Future<Object?> _decode(String text) async => jsonDecode(text);

// Top-level: the closure sent to the isolate captures only [text].
Future<Object?> _decodeLarge(
  String pluginId,
  String text,
  HostCallCancellation cancellation,
) => runOffUi(pluginId, _encodedResult(text), cancellation: cancellation);

EncodedHostResult Function() _encodedResult(String text) =>
    () => EncodedHostResult(jsonDecode(text));

/// The arguments of `storage.set` with the value already encoded.
List<Object?> prepareStorageSet(List<Object?> args) =>
    args.length == 2 ? [args[0], EncodedStorageValue(args[1])] : args;

/// A value in the form it is stored in. Plugin data is plain JSON, so a
/// plugin cannot pass one itself.
final class EncodedStorageValue {
  factory EncodedStorageValue(Object? value) {
    if (!_isJson(value, 0)) return const EncodedStorageValue._(null, 0);
    final json = jsonEncode(value);
    return EncodedStorageValue._(json, utf8.encode(json).length);
  }

  const EncodedStorageValue._(this.json, this.bytes);

  /// The compact JSON text, or null when the value is not a JSON value.
  final String? json;

  /// The UTF-8 bytes of [json].
  final int bytes;
}

bool _isJson(Object? v, int depth) {
  if (depth > maxPluginValueDepth) return false;
  return switch (v) {
    null || bool() => true,
    String() => !_hasLoneSurrogate(v),
    int() => true,
    double() => v.isFinite,
    List<Object?>() => v.every((e) => _isJson(e, depth + 1)),
    Map<Object?, Object?>() => v.entries.every(
      (e) =>
          e.key is String &&
          !_hasLoneSurrogate(e.key! as String) &&
          _isJson(e.value, depth + 1),
    ),
    _ => false,
  };
}
