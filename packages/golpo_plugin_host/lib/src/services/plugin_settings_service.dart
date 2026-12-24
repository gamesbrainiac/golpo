/// `host.settings` (task 3.8 of add-plugin-runtime; plugin-host-api spec,
/// "Settings and logging services"): `settings.get(key)` and
/// `settings.all()` return the user's current value of each setting the
/// plugin's manifest declares, falling back to the declared default.
///
/// **Declarations** come from a lookup the caller supplies (the installed
/// manifest's `settings` list, see [PluginSettingsLookup]); the plugin id is
/// always the one of the [HostRequest].
///
/// **Stored values** come from a [PluginSettingsStore] port. The user's
/// settings table (`plugin_settings`) and its settings UI are a later task;
/// until then the app passes an [InMemoryPluginSettingsStore] or its own
/// adapter. A stored value is used only when it fits the declared type (a
/// `string`, `boolean`, `integer` or `enum` value that is one of the
/// declared options); otherwise the declared default is returned. Stored
/// values for undeclared keys are never returned.
///
/// **Undeclared keys.** The spec says the plugin receives `undefined`. A
/// host result is JSON and cannot carry `undefined`, so `settings.get` of an
/// undeclared key resolves to null (the same wire value as "no value").
///
/// **Secret settings** (host API 1.1, add-librivox-debrid D1): a setting of
/// type `secret` is never read from [PluginSettingsStore]. `settings.get`
/// of a secret key resolves to null and `settings.all` leaves secret keys
/// out. `settings.secret(key)` reads the value from the
/// [SecretSettingsStore] (the platform keychain), which registers it with
/// the plugin's `SecretRegistry` before it is returned; null when unset.
/// A key that is not a declared secret setting is refused with
/// `plugin-fault` reason `invalid-argument`. A locked keychain is
/// `rate-limited` reason `secure-storage-locked`, any other keystore
/// failure `plugin-fault` reason `secure-storage-unavailable` (the
/// reasons of `host.secureStorage`); no message ever carries a value.
///
/// **Errors** are [HostCallError]s: `plugin-fault` with reason
/// `invalid-argument` for a call of the wrong shape (the key must be a
/// string; `settings.all` takes no arguments). A store failure reaches the
/// plugin as the generic `host-error` the router produces for any other
/// exception.
library;

import 'package:golpo_core/golpo_core.dart';

import '../runtime/host_bridge.dart';
import 'host_service_router.dart';
import 'secret_settings_store.dart';
import 'secure_key_value_store.dart';
import 'secure_storage_service.dart' show SecureStorageErrors;

/// The user's stored setting values, by plugin id. Port for the
/// `plugin_settings` table (a later task); nothing here reads a database.
abstract interface class PluginSettingsStore {
  /// The stored values of [pluginId] by key. May include keys the manifest
  /// does not declare; the service ignores those. Values are as stored and
  /// are checked against the declaration by the service.
  Future<Map<String, Object?>> valuesFor(String pluginId);

  /// Deletes every stored value of [pluginId] (plugin removal, task 5.9).
  Future<void> deleteForPlugin(String pluginId);
}

/// A [PluginSettingsStore] held in memory, for tests and until the settings
/// table exists.
final class InMemoryPluginSettingsStore implements PluginSettingsStore {
  InMemoryPluginSettingsStore([
    Map<String, Map<String, Object?>> values = const {},
  ]) : _values = {
         for (final e in values.entries)
           e.key: Map<String, Object?>.of(e.value),
       };

  final Map<String, Map<String, Object?>> _values;

  /// Stores [value] under [key] for [pluginId].
  void set(String pluginId, String key, Object? value) {
    (_values[pluginId] ??= {})[key] = value;
  }

  @override
  Future<Map<String, Object?>> valuesFor(String pluginId) async =>
      Map<String, Object?>.unmodifiable(_values[pluginId] ?? const {});

  @override
  Future<void> deleteForPlugin(String pluginId) async =>
      _values.remove(pluginId);
}

/// The declared settings of [pluginId], in declaration order, or null when
/// no plugin with that id is installed (then it declares nothing).
typedef PluginSettingsLookup = List<SettingField>? Function(String pluginId);

/// The `settings.get` and `settings.all` handlers of one host.
final class PluginSettingsService {
  /// A service reading stored values from [store], declarations from
  /// [declarations] and secret values from [secrets] (without it,
  /// `settings.secret` fails as unavailable).
  PluginSettingsService({
    required this.store,
    required this.declarations,
    this.secrets,
  });

  /// Where stored values come from.
  final PluginSettingsStore store;

  /// The declared settings of each plugin.
  final PluginSettingsLookup declarations;

  /// Where `secret` setting values come from.
  final SecretSettingsStore? secrets;

  /// The handlers of `settings.get`, `settings.all` and `settings.secret`
  /// (granted from host API 1.1 by the member table), for a
  /// [HostServiceRouter]. They validate the call's arguments strictly.
  Map<String, HostMemberHandler> get hostMembers => {
    'settings.get': (r) async {
      final key = _args(r, 1)[0];
      if (key is! String) throw _invalid('the key must be a string');
      return get(r.pluginId, key);
    },
    'settings.all': (r) async {
      _args(r, 0);
      return all(r.pluginId);
    },
    'settings.secret': (r) async {
      final key = _args(r, 1)[0];
      if (key is! String) throw _invalid('the key must be a string');
      return secret(r.pluginId, key);
    },
  };

  /// `host.settings.secret(key)`: the value of [pluginId]'s secret setting
  /// [key], registered for redaction before it is returned, or null when
  /// it is not set. Fails with a [HostCallError].
  Future<String?> secret(String pluginId, String key) async {
    final field = _field(pluginId, key);
    if (field == null || field.type != SettingType.secret) {
      throw _invalid('settings.secret takes the key of a secret setting');
    }
    final from = secrets;
    if (from == null) throw SecureStorageErrors.unavailable;
    try {
      return await from.read(pluginId, key);
    } on SecureStoreException catch (e) {
      throw e.failure == SecureStoreFailure.locked
          ? SecureStorageErrors.locked
          : SecureStorageErrors.unavailable;
    } on SecretSettingRejected {
      throw _invalid('settings.secret takes the key of a secret setting');
    } on HostCallError {
      rethrow;
    } on Object {
      throw SecureStorageErrors.unavailable;
    }
  }

  SettingField? _field(String pluginId, String key) {
    for (final f in declarations(pluginId) ?? const <SettingField>[]) {
      if (f.key == key) return f;
    }
    return null;
  }

  /// The effective value of the setting [key] of [pluginId]: the stored
  /// value when it fits the declaration, else the declared default. Null
  /// when [key] is not declared or is a `secret` setting (read only
  /// through [secret]).
  Future<Object?> get(String pluginId, String key) async {
    final field = _field(pluginId, key);
    if (field == null || field.type == SettingType.secret) return null;
    final stored = await store.valuesFor(pluginId);
    return _effective(field, stored);
  }

  /// The effective value of every declared setting of [pluginId] except
  /// `secret` ones, keyed by setting key, in declaration order.
  Future<Map<String, Object?>> all(String pluginId) async {
    final fields = [
      for (final f in declarations(pluginId) ?? const <SettingField>[])
        if (f.type != SettingType.secret) f,
    ];
    if (fields.isEmpty) return <String, Object?>{};
    final stored = await store.valuesFor(pluginId);
    return {for (final f in fields) f.key: _effective(f, stored)};
  }
}

Object? _effective(SettingField field, Map<String, Object?> stored) {
  if (stored.containsKey(field.key) && _fits(field, stored[field.key])) {
    return stored[field.key];
  }
  return field.defaultValue;
}

/// Whether a stored [value] is valid for [field]'s declared type.
bool _fits(SettingField field, Object? value) => switch (field.type) {
  SettingType.string => value is String,
  SettingType.boolean => value is bool,
  SettingType.integer => value is int,
  SettingType.enumeration =>
    value is String && field.options.any((o) => o.value == value),
  // A secret is never read from ordinary stored settings (it is read only
  // through `host.settings.secret`), so a stored value never fits.
  SettingType.secret => false,
};

HostCallError _invalid(String message) =>
    HostCallError('plugin-fault', message, reason: 'invalid-argument');

List<Object?> _args(HostRequest r, int count) {
  if (r.args.length != count) {
    throw _invalid('${r.member} takes $count argument${count == 1 ? '' : 's'}');
  }
  return r.args;
}
