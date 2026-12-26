/// `host.secureStorage` (task 3.7 of add-plugin-runtime; plugin-host-api
/// spec, "Private secure storage"; design D6): `get(key)`, `set(key,
/// value)` and `remove(key)` over string values, at most
/// [maxSecureStorageEntries] entries of [maxSecureStorageValueBytes] each,
/// kept in the platform secure store ([SecureKeyValueStore]) in a namespace
/// private to the plugin.
///
/// ## Who gets it
///
/// Only plugins whose manifest sets `permissions.secureStorage`: the host
/// API table (`host_api.dart`) grants `secureStorage.*` from that flag, and
/// the runtime refuses a request for a member it did not grant, so this
/// service never sees one from another plugin.
///
/// ## Namespacing
///
/// A plugin's key `k` is stored as `golpo.plugin.<pluginId>.<k>`
/// ([securePluginItemKey]), where `<pluginId>` is always
/// [HostRequest.pluginId] (the verified manifest id the runtime was made
/// with), never a value from plugin code. Plugin ids contain dots, so keys
/// may not: a key is 1 to [maxSecureStorageKeyChars] characters of
/// `A-Z a-z 0-9 _ -`. A stored name therefore splits in exactly one way
/// (the key is what follows the last dot), so plugin `a.b` can never reach
/// an item of plugin `a.b.c` (whose names all start with `golpo.plugin.
/// a.b.c.`), and a "key" that looks like another plugin's stored name is
/// refused as a key. Every prefix listing is filtered the same way
/// ([_ownKey]).
///
/// The host's secret settings (`secret_settings_store.dart`) are stored as
/// `golpo.plugin.<id>.setting.<key>`, which is the secure-storage name of
/// key `<key>` of a plugin whose id is `<id>.setting`. So a plugin whose id
/// ends in `.setting` ([collidesWithSecretSettings]) gets no secure
/// storage: every call is refused as not available, [preloadSecrets] reads
/// nothing, and a wipe deletes only names in its own stored index (never a
/// prefix listing, which would find the other plugin's secrets).
///
/// ## Index and quota
///
/// Keystores do not count entries reliably (Android's `readAll` decrypts
/// every value and fails as a whole on one bad item), so each plugin has an
/// index of its key names, stored in the secure store itself under
/// `golpo.pluginindex.<pluginId>` as `{"v":1,"keys":[...]}`. It holds names
/// only, never values. It lives beside the secrets rather than in the
/// database so both share one lifecycle: on iOS keychain items survive an
/// app reinstall that wipes the database, and an index there would then
/// describe secrets it can no longer find.
///
/// The first operation on a plugin in a process loads the index and
/// reconciles it with a prefix listing when the store can list (the
/// listing wins: it shows what really exists). A new key is added to the
/// stored index before its value is written, and removed after its value
/// is deleted, so a crash between the two leaves a name without a value
/// (dropped at the next reconciliation or [preloadSecrets]), never a value
/// without a name. A lost or unreadable index is rebuilt from the listing;
/// [deleteForPlugin] deletes the union of index and listing.
///
/// All operations of one plugin run one after another (a per-plugin queue),
/// so two concurrent `set`s of new keys at 31 entries cannot both succeed.
/// One service instance must own the namespace in the process.
///
/// ## Errors (delivered to plugin code; fixed messages, never a value)
///
/// * malformed arguments, key or value: `plugin-fault` reason
///   `invalid-argument`;
/// * a value over 8 KB (UTF-8) or a 33rd entry: `plugin-fault` reason
///   `storage-quota` (the spec's quota reason for `host.storage`); nothing
///   is changed;
/// * keychain locked (before the first unlock after a restart):
///   `rate-limited` reason `secure-storage-locked` with
///   [secureStorageLockedRetryAfterSeconds]: it is temporary and must not
///   count as a fault of the plugin;
/// * keystore unavailable, or any unexpected failure: `plugin-fault` reason
///   `secure-storage-unavailable`;
/// * an item that cannot be decrypted (a restore onto other hardware)
///   reads as absent (`null`), like a missing one, and is deleted, so it
///   can be set again.
///
/// ## Secrets and logs
///
/// As `SecretRegistry` asks: every value a plugin writes is added before it
/// is written, every value read is added before it is returned, and
/// [preloadSecrets] adds what a plugin already has when its runtime
/// starts. Nothing is removed on overwrite or delete; [deleteForPlugin]
/// (plugin removal) clears the plugin's registrations.
library;

import 'dart:async';
import 'dart:convert';

import '../logging/secret_registry.dart';
import '../policy.dart';
import '../runtime/host_bridge.dart';
import 'host_service_router.dart';
import 'secret_settings_store.dart' show collidesWithSecretSettings;
import 'secure_key_value_store.dart';

/// The prefix of every plugin secure-storage item.
const String securePluginKeyPrefix = 'golpo.plugin.';

/// The prefix of the per-plugin key index items.
const String securePluginIndexPrefix = 'golpo.pluginindex.';

/// The stored name of [pluginId]'s secure-storage key [key].
String securePluginItemKey(String pluginId, String key) =>
    '$securePluginKeyPrefix$pluginId.$key';

/// The stored name of [pluginId]'s key index.
String securePluginIndexKey(String pluginId) =>
    '$securePluginIndexPrefix$pluginId';

final _keyPattern = RegExp(r'^[A-Za-z0-9_-]+$');

// The manifest id rule (golpo_core `manifest_validators.dart`).
final _pluginIdPattern = RegExp(
  r'^[a-z][a-z0-9]*(-[a-z0-9]+)*(\.[a-z0-9]+(-[a-z0-9]+)*)+$',
);

/// Whether [key] is a valid secure-storage key.
bool isValidSecureStorageKey(Object? key) =>
    key is String &&
    key.isNotEmpty &&
    key.length <= maxSecureStorageKeyChars &&
    _keyPattern.hasMatch(key);

/// The refusals of `host.secureStorage`, as delivered to plugin code.
abstract final class SecureStorageErrors {
  static const invalidArguments = HostCallError(
    'plugin-fault',
    'Wrong arguments for secure storage',
    reason: 'invalid-argument',
  );
  static const invalidKey = HostCallError(
    'plugin-fault',
    'Secure storage keys are 1 to $maxSecureStorageKeyChars letters, '
        'digits, "_" or "-"',
    reason: 'invalid-argument',
  );
  static const invalidValue = HostCallError(
    'plugin-fault',
    'Secure storage values must be valid text',
    reason: 'invalid-argument',
  );
  static const valueTooLarge = HostCallError(
    'plugin-fault',
    'The value is larger than secure storage allows (8 KB)',
    reason: 'storage-quota',
  );
  static const full = HostCallError(
    'plugin-fault',
    'Secure storage is full ($maxSecureStorageEntries entries)',
    reason: 'storage-quota',
  );
  static const locked = HostCallError(
    'rate-limited',
    'Secure storage is locked until the device is unlocked',
    reason: 'secure-storage-locked',
    retryAfterSeconds: secureStorageLockedRetryAfterSeconds,
  );
  static const unavailable = HostCallError(
    'plugin-fault',
    'Secure storage is not available on this device',
    reason: 'secure-storage-unavailable',
  );
  static const notAvailable = HostCallError(
    'plugin-fault',
    'host services are not available',
    reason: 'host-error',
  );
}

/// See the library documentation.
final class PluginSecureStorageService implements HostDispatcher {
  /// Plugin code reaches [store] only through this service; [secrets] is
  /// the registry log redaction reads.
  PluginSecureStorageService({required this._store, required this._secrets});

  final SecureKeyValueStore _store;
  final SecretRegistry _secrets;

  /// Each plugin's key names, once loaded in this process.
  final Map<String, Set<String>> _indexes = {};

  /// The tail of each plugin's operation queue.
  final Map<String, Future<void>> _tails = {};

  /// The members this service handles, for `HostServiceRouter.addAll`.
  Map<String, HostMemberHandler> get handlers => {
    'secureStorage.get': dispatch,
    'secureStorage.set': dispatch,
    'secureStorage.remove': dispatch,
  };

  /// Handles `secureStorage.get`, `secureStorage.set` and
  /// `secureStorage.remove` with exactly their arguments: `(key)`,
  /// `(key, value)`, `(key)`.
  @override
  Future<Object?> dispatch(HostRequest request) async {
    final pluginId = request.pluginId;
    if (!_usable(pluginId)) throw SecureStorageErrors.notAvailable;
    final args = request.args;
    switch (request.member) {
      case 'secureStorage.get':
        if (args.length != 1) throw SecureStorageErrors.invalidArguments;
        return get(pluginId, args[0]);
      case 'secureStorage.set':
        if (args.length != 2) throw SecureStorageErrors.invalidArguments;
        await set(pluginId, args[0], args[1]);
        return null;
      case 'secureStorage.remove':
        if (args.length != 1) throw SecureStorageErrors.invalidArguments;
        await remove(pluginId, args[0]);
        return null;
    }
    throw SecureStorageErrors.notAvailable;
  }

  /// `host.secureStorage.get(key)`: the value, or null when there is none
  /// (or it can no longer be decrypted). Fails with a [HostCallError].
  Future<String?> get(String pluginId, Object? key) async {
    final k = _key(pluginId, key);
    return _guarded(pluginId, () async {
      final value = await _readItem(pluginId, k);
      if (value != null) _secrets.add(pluginId, value);
      return value;
    });
  }

  /// `host.secureStorage.set(key, value)`. Fails with a [HostCallError];
  /// on failure nothing is changed.
  Future<void> set(String pluginId, Object? key, Object? value) async {
    final k = _key(pluginId, key);
    final v = _value(value);
    _secrets.add(pluginId, v);
    return _guarded(pluginId, () async {
      final index = await _loadIndex(pluginId);
      final isNew = !index.contains(k);
      if (isNew && index.length >= maxSecureStorageEntries) {
        throw SecureStorageErrors.full;
      }
      if (isNew) {
        await _writeIndex(pluginId, {...index, k});
        index.add(k);
      }
      try {
        await _store.write(securePluginItemKey(pluginId, k), v);
      } on Object {
        if (isNew) {
          index.remove(k);
          await _tryWriteIndex(pluginId, index);
        }
        rethrow;
      }
    });
  }

  /// `host.secureStorage.remove(key)`; removing a missing key succeeds.
  /// Fails with a [HostCallError].
  Future<void> remove(String pluginId, Object? key) async {
    final k = _key(pluginId, key);
    return _guarded(pluginId, () async {
      final index = await _loadIndex(pluginId);
      await _store.delete(securePluginItemKey(pluginId, k));
      if (index.remove(k)) await _tryWriteIndex(pluginId, index);
    });
  }

  /// Adds every value [pluginId] has in secure storage to the secret
  /// registry, so log redaction hides a value the plugin kept elsewhere and
  /// logs before reading it again. Await it before the plugin's code runs:
  /// `PluginScheduler.beforeLoad` is the seam (the app wires
  /// `beforeLoad: secureStorage.preloadSecrets`). Never throws: a locked or
  /// unavailable keystore leaves nothing to preload (the plugin cannot read
  /// the values either). Also drops index names whose value is gone.
  Future<void> preloadSecrets(String pluginId) {
    if (!_usable(pluginId)) return Future.value();
    return _serial(pluginId, () async {
      final Set<String> index;
      try {
        index = await _loadIndex(pluginId);
      } on Object {
        return;
      }
      var changed = false;
      for (final k in index.toList()) {
        final String? value;
        try {
          value = await _readItem(pluginId, k, updateIndex: false);
        } on Object {
          break;
        }
        if (value == null) {
          index.remove(k);
          changed = true;
        } else {
          _secrets.add(pluginId, value);
        }
      }
      if (changed) await _tryWriteIndex(pluginId, index);
    }).then<void>((_) {}, onError: (Object _) {});
  }

  /// Wipes [pluginId]'s secure storage and keeps its secret registrations
  /// (log entries already written keep being redacted on export). For the
  /// wipe after `signOut` (spec, "Account contract"). Throws
  /// [SecureStoreException] when an item could not be deleted (call again).
  Future<void> clear(String pluginId) {
    _checkPluginId(pluginId);
    return _serial(pluginId, () => _wipe(pluginId));
  }

  /// Wipes [pluginId]'s secure storage and forgets its secrets in the
  /// registry. Plugin management calls it when a plugin is removed and
  /// before a fresh install under an id (design D9: data is never
  /// inherited by a fresh install; iOS keeps keychain items across an app
  /// reinstall, so an install without an install record must call it too).
  /// A plugin update keeps secure storage. Throws [SecureStoreException]
  /// when an item could not be deleted; the registry is then kept, and
  /// calling again retries.
  Future<void> deleteForPlugin(String pluginId) {
    _checkPluginId(pluginId);
    return _serial(pluginId, () async {
      await _wipe(pluginId);
      _secrets.clearPlugin(pluginId);
    });
  }

  // -------------------------------------------------------------------------

  void _checkPluginId(String pluginId) {
    if (!_pluginIdPattern.hasMatch(pluginId)) {
      throw ArgumentError.value('(hidden)', 'pluginId', 'not a plugin id');
    }
  }

  /// Whether [pluginId] may have secure storage: a valid id that does not
  /// overlap the host's secret settings names.
  static bool _usable(String pluginId) =>
      _pluginIdPattern.hasMatch(pluginId) &&
      !collidesWithSecretSettings(pluginId);

  String _key(String pluginId, Object? key) {
    if (!_usable(pluginId)) throw SecureStorageErrors.notAvailable;
    if (!isValidSecureStorageKey(key)) throw SecureStorageErrors.invalidKey;
    return key! as String;
  }

  String _value(Object? value) {
    if (value is! String) throw SecureStorageErrors.invalidValue;
    // Refused from its length, without scanning it.
    if (value.length > maxSecureStorageValueBytes) {
      throw SecureStorageErrors.valueTooLarge;
    }
    if (_hasLoneSurrogate(value)) throw SecureStorageErrors.invalidValue;
    // At most 3 UTF-8 bytes per UTF-16 unit: skip encoding short values.
    if (value.length * 3 > maxSecureStorageValueBytes &&
        utf8.encode(value).length > maxSecureStorageValueBytes) {
      throw SecureStorageErrors.valueTooLarge;
    }
    return value;
  }

  /// Runs [op] in [pluginId]'s queue, turning store failures into the
  /// refusals plugin code receives.
  Future<T> _guarded<T>(String pluginId, Future<T> Function() op) =>
      _serial(pluginId, () async {
        try {
          return await op();
        } on HostCallError {
          rethrow;
        } on SecureStoreException catch (e) {
          throw e.failure == SecureStoreFailure.locked
              ? SecureStorageErrors.locked
              : SecureStorageErrors.unavailable;
        } on Object {
          throw SecureStorageErrors.unavailable;
        }
      });

  Future<T> _serial<T>(String pluginId, Future<T> Function() op) {
    final previous = _tails[pluginId] ?? Future<void>.value();
    final result = previous.then((_) => op());
    final tail = result.then<void>((_) {}, onError: (Object _) {});
    _tails[pluginId] = tail;
    unawaited(
      tail.then((_) {
        if (identical(_tails[pluginId], tail)) _tails.remove(pluginId);
      }),
    );
    return result;
  }

  /// Reads [pluginId]'s item [key]. A corrupt item is deleted (best
  /// effort) and reads as null; with [updateIndex] it also leaves the
  /// loaded index.
  Future<String?> _readItem(
    String pluginId,
    String key, {
    bool updateIndex = true,
  }) async {
    final name = securePluginItemKey(pluginId, key);
    try {
      return await _store.read(name);
    } on SecureStoreException catch (e) {
      if (e.failure != SecureStoreFailure.corrupt) rethrow;
    }
    try {
      await _store.delete(name);
    } on SecureStoreException {
      return null;
    }
    final index = _indexes[pluginId];
    if (updateIndex && index != null && index.remove(key)) {
      await _tryWriteIndex(pluginId, index);
    }
    return null;
  }

  /// [pluginId]'s key names, loaded (and reconciled) once per process.
  Future<Set<String>> _loadIndex(String pluginId) async {
    final cached = _indexes[pluginId];
    if (cached != null) return cached;
    Set<String>? stored;
    try {
      stored = _decodeIndex(await _store.read(securePluginIndexKey(pluginId)));
    } on SecureStoreException catch (e) {
      if (e.failure != SecureStoreFailure.corrupt) rethrow;
    }
    final listed = await _tryList(pluginId);
    final keys = listed ?? stored ?? <String>{};
    if (stored == null ||
        stored.length != keys.length ||
        !stored.containsAll(keys)) {
      await _tryWriteIndex(pluginId, keys);
    }
    // Lost index and no listing: the count restarts from zero. Items that
    // exist but are not indexed stay readable and are indexed when set.
    return _indexes[pluginId] = keys;
  }

  /// [pluginId]'s keys from a prefix listing, or null when the store
  /// cannot list or the listing fails on an undecryptable item.
  Future<Set<String>?> _tryList(String pluginId) async {
    // The listing would also find another plugin's secret settings.
    if (collidesWithSecretSettings(pluginId)) return null;
    final Set<String>? all;
    try {
      all = await _store.keysWithPrefix('$securePluginKeyPrefix$pluginId.');
    } on SecureStoreException catch (e) {
      if (e.failure != SecureStoreFailure.corrupt) rethrow;
      return null;
    }
    if (all == null) return null;
    return {
      for (final name in all)
        if (_ownKey(pluginId, name) case final String k) k,
    };
  }

  /// The key of [name] when [name] is an item of [pluginId] (and not of a
  /// plugin whose id starts with `<pluginId>.`).
  static String? _ownKey(String pluginId, String name) {
    final prefix = '$securePluginKeyPrefix$pluginId.';
    if (!name.startsWith(prefix)) return null;
    final key = name.substring(prefix.length);
    return isValidSecureStorageKey(key) ? key : null;
  }

  static Set<String>? _decodeIndex(String? raw) {
    if (raw == null) return <String>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, Object?> &&
          decoded['v'] == 1 &&
          decoded['keys'] is List<Object?>) {
        final keys = decoded['keys']! as List<Object?>;
        if (keys.every(isValidSecureStorageKey)) {
          return {for (final k in keys) k! as String};
        }
      }
    } on FormatException {
      // Unreadable: treated as lost.
    }
    return null;
  }

  Future<void> _writeIndex(String pluginId, Set<String> keys) => _store.write(
    securePluginIndexKey(pluginId),
    jsonEncode({'v': 1, 'keys': keys.toList()..sort()}),
  );

  Future<void> _tryWriteIndex(String pluginId, Set<String> keys) async {
    try {
      await _writeIndex(pluginId, keys);
    } on SecureStoreException {
      // Reconciled at the next load.
    }
  }

  /// Deletes every item of [pluginId] that the stored index, the loaded
  /// index or a prefix listing names, then the index. Throws the first
  /// failure after trying everything.
  Future<void> _wipe(String pluginId) async {
    SecureStoreException? failure;
    final keys = <String>{...?_indexes[pluginId]};
    try {
      keys.addAll(
        _decodeIndex(await _store.read(securePluginIndexKey(pluginId))) ??
            const {},
      );
    } on SecureStoreException catch (e) {
      if (e.failure != SecureStoreFailure.corrupt) failure ??= e;
    }
    try {
      keys.addAll(await _tryList(pluginId) ?? const {});
    } on SecureStoreException catch (e) {
      failure ??= e;
    }
    for (final k in keys) {
      try {
        await _store.delete(securePluginItemKey(pluginId, k));
      } on SecureStoreException catch (e) {
        failure ??= e;
      }
    }
    _indexes.remove(pluginId);
    if (failure != null) throw failure;
    await _store.delete(securePluginIndexKey(pluginId));
  }

  /// Never shows a key or value.
  @override
  String toString() =>
      'PluginSecureStorageService(${_indexes.length} plugins loaded)';
}

bool _hasLoneSurrogate(String s) {
  for (var i = 0; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    if (c >= 0xD800 && c <= 0xDBFF) {
      if (i + 1 < s.length) {
        final d = s.codeUnitAt(i + 1);
        if (d >= 0xDC00 && d <= 0xDFFF) {
          i++;
          continue;
        }
      }
      return true;
    }
    if (c >= 0xDC00 && c <= 0xDFFF) return true;
  }
  return false;
}
