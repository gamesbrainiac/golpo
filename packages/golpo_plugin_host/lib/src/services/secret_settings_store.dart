/// The host's store of `secret` setting values (add-librivox-debrid design
/// D1; task 1.4): API keys a listener types into a plugin's settings.
///
/// ## Where a value lives
///
/// Only in the platform secure store ([SecureKeyValueStore], the same port
/// `host.secureStorage` and content keys use; the app passes its
/// `FlutterSecureKeyValueStore`), under [secretSettingItemKey]:
/// `golpo.plugin.<pluginId>.setting.<key>`. Never in the `plugin_settings`
/// table (`LibraryPluginSettingsStore` refuses a secret), so never in a
/// backup. In memory a value exists only while an operation of this store
/// runs, in the [SecretRegistry] (for log redaction), and in what a caller
/// does with a value it read (`host.settings.secret` hands it to the
/// plugin).
///
/// ## Names
///
/// Setting keys match `^[A-Za-z][A-Za-z0-9_]*$` (no dot), so a name splits
/// in one way: what follows the last `.setting.` is the key. A listing of
/// `golpo.plugin.<id>.setting.` can also return items of a plugin whose id
/// starts with `<id>.setting.`; such names have a dot after the prefix and
/// are skipped. The one overlap with the plugin's own `host.secureStorage`
/// namespace (`golpo.plugin.<id>.<k>`) is a plugin whose id is
/// `<id>.setting`: [PluginSecureStorageService] refuses secure storage to
/// every plugin id whose last label is `setting` for that reason
/// ([collidesWithSecretSettings]).
///
/// ## Secrets and logs
///
/// Every value written is added to the plugin's [SecretRegistry] entry
/// before it is written, every value read is added before it is returned,
/// and [preloadSecrets] adds every declared secret when the plugin's runtime
/// loads. Nothing is removed from the registry on delete: entries in flight
/// and the plugin's memory may still hold the old value.
///
/// ## Errors
///
/// [SecretSettingRejected] (a refused write or read: the reason only) and
/// [SecureStoreException] (the keystore failed: the failure kind only).
/// Neither ever carries a value or its length.
library;

import 'package:golpo_core/golpo_core.dart';

import '../logging/secret_registry.dart';
import 'plugin_settings_service.dart' show PluginSettingsLookup;
import 'secure_key_value_store.dart';

/// The part between the plugin id and the key in a secret setting's name.
const String secretSettingInfix = '.setting.';

/// The keychain name of [pluginId]'s secret setting [key].
String secretSettingItemKey(String pluginId, String key) =>
    '${secretSettingPrefix(pluginId)}$key';

/// The prefix of every keychain name of [pluginId]'s secret settings.
String secretSettingPrefix(String pluginId) =>
    'golpo.plugin.$pluginId$secretSettingInfix';

/// Whether [pluginId]'s `host.secureStorage` namespace
/// (`golpo.plugin.<pluginId>.<k>`) overlaps another plugin's secret
/// settings (`golpo.plugin.<parent>.setting.<k>`): true when the id's last
/// label is `setting`.
bool collidesWithSecretSettings(String pluginId) =>
    pluginId.endsWith('.setting');

final _settingKeyPattern = RegExp(r'^[A-Za-z][A-Za-z0-9_]*$');

// The manifest id rule (golpo_core `manifest_validators.dart`).
final _pluginIdPattern = RegExp(
  r'^[a-z][a-z0-9]*(-[a-z0-9]+)*(\.[a-z0-9]+(-[a-z0-9]+)*)+$',
);

/// Why a secret setting operation was refused.
enum SecretSettingProblem {
  /// The key is not a declared `secret` setting of the plugin.
  notDeclared,

  /// The value is empty or only white space (spec "Blank value not
  /// saved"): nothing is stored and an existing value stays.
  blank,

  /// The trimmed value is longer than
  /// `ManifestLimits.secretSettingMaxChars`.
  tooLong,

  /// The value is not a string or is not valid text (a lone surrogate).
  invalidText,

  /// The plugin id or key is malformed.
  malformedName,
}

/// A refused secret setting operation. Carries the plugin id, the setting
/// key and the [problem], never the value or its length.
final class SecretSettingRejected implements Exception {
  const SecretSettingRejected(this.pluginId, this.key, this.problem);

  final String pluginId;
  final String key;
  final SecretSettingProblem problem;

  @override
  String toString() =>
      'SecretSettingRejected($pluginId, $key): ${switch (problem) {
        SecretSettingProblem.notDeclared => 'not a declared secret setting',
        SecretSettingProblem.blank => 'the value is blank',
        SecretSettingProblem.tooLong => 'the value is longer than '
            '${ManifestLimits.secretSettingMaxChars} characters',
        SecretSettingProblem.invalidText => 'the value is not valid text',
        SecretSettingProblem.malformedName => 'not a valid setting name',
      }}';
}

/// See the library documentation.
final class SecretSettingsStore {
  /// Values go to [store]; every value read or written is registered with
  /// [secrets]; [declarations] says which keys are `secret` settings.
  SecretSettingsStore({
    required this._store,
    required this._secrets,
    required this.declarations,
  });

  final SecureKeyValueStore _store;
  final SecretRegistry _secrets;

  /// The declared settings of each plugin (the installed manifest).
  final PluginSettingsLookup declarations;

  /// Whether [key] is a declared `secret` setting of [pluginId].
  bool isSecretSetting(String pluginId, String key) =>
      _declaredSecretKeys(pluginId).contains(key);

  /// The value of [pluginId]'s secret setting [key], registered with the
  /// secret registry before it is returned, or null when it is not set. An
  /// item the keystore can no longer decrypt reads as not set and is
  /// deleted (best effort). Throws [SecretSettingRejected] for a key that
  /// is not a declared secret, [SecureStoreException] when the keystore is
  /// locked or unavailable.
  Future<String?> read(String pluginId, String key) async {
    _checkDeclared(pluginId, key);
    final name = secretSettingItemKey(pluginId, key);
    final String? value;
    try {
      value = await _store.read(name);
    } on SecureStoreException catch (e) {
      if (e.failure != SecureStoreFailure.corrupt) rethrow;
      try {
        await _store.delete(name);
      } on SecureStoreException {
        // Tried again at the next read.
      }
      return null;
    }
    if (value == null || value.isEmpty) return null;
    _secrets.add(pluginId, value);
    return value;
  }

  /// Whether [pluginId]'s secret setting [key] is set (for the settings
  /// row's "Set" / "Not set"). Same errors as [read].
  Future<bool> isSet(String pluginId, String key) async =>
      await read(pluginId, key) != null;

  /// Stores [value], trimmed, as [pluginId]'s secret setting [key],
  /// replacing any value. Throws [SecretSettingRejected] (nothing changes)
  /// for an undeclared or non-secret key, a value that is not a string or
  /// not valid text, a blank value, or one longer than
  /// `ManifestLimits.secretSettingMaxChars` after trimming; throws
  /// [SecureStoreException] when the keystore fails.
  Future<void> write(String pluginId, String key, Object? value) async {
    _checkDeclared(pluginId, key);
    if (value is! String || _hasLoneSurrogate(value)) {
      throw SecretSettingRejected(
        pluginId,
        key,
        SecretSettingProblem.invalidText,
      );
    }
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      throw SecretSettingRejected(pluginId, key, SecretSettingProblem.blank);
    }
    if (trimmed.length > ManifestLimits.secretSettingMaxChars) {
      throw SecretSettingRejected(pluginId, key, SecretSettingProblem.tooLong);
    }
    _secrets.add(pluginId, trimmed);
    await _store.write(secretSettingItemKey(pluginId, key), trimmed);
  }

  /// Deletes [pluginId]'s secret setting [key] (the settings row's Remove,
  /// or an update that drops or retypes the setting). Works for keys the
  /// manifest no longer declares. Deleting an unset key succeeds. Throws
  /// [SecureStoreException] when the keystore fails.
  Future<void> delete(String pluginId, String key) async {
    _checkName(pluginId, key);
    await _store.delete(secretSettingItemKey(pluginId, key));
  }

  /// Deletes every secret setting of [pluginId] (plugin removal): the
  /// items a prefix listing finds, the keys the current manifest declares
  /// as secret, and [knownKeys] (pass the old manifest's secret keys when
  /// the manifest is already gone: a keystore that cannot list relies on
  /// them). Tries every item, then throws the first [SecureStoreException];
  /// calling again retries. Does not touch the secret registry (the
  /// removal path clears it).
  Future<void> deleteAll(
    String pluginId, {
    Iterable<String> knownKeys = const [],
  }) async {
    _checkPluginId(pluginId);
    SecureStoreException? failure;
    final keys = <String>{
      ..._declaredSecretKeys(pluginId),
      for (final k in knownKeys)
        if (_settingKeyPattern.hasMatch(k)) k,
    };
    final prefix = secretSettingPrefix(pluginId);
    try {
      final listed = await _store.keysWithPrefix(prefix);
      for (final name in listed ?? const <String>{}) {
        final key = name.substring(prefix.length);
        if (_settingKeyPattern.hasMatch(key)) keys.add(key);
      }
    } on SecureStoreException catch (e) {
      // A listing that fails on an undecryptable item still leaves the
      // known keys to delete.
      if (e.failure != SecureStoreFailure.corrupt) failure = e;
    }
    for (final key in keys) {
      try {
        await _store.delete(secretSettingItemKey(pluginId, key));
      } on SecureStoreException catch (e) {
        failure ??= e;
      }
    }
    if (failure != null) throw failure;
  }

  /// Deletes the keychain items of [pluginId]'s secret settings that the
  /// current manifest does not declare as `secret` (an update dropped or
  /// retyped them), plus the [alsoKeys] whatever their declaration (keys an
  /// update turned from ordinary into secret must start unset). The items a
  /// prefix listing finds are included, so a failed earlier attempt is
  /// finished by a later one. Does nothing when no manifest is known for
  /// the plugin. Tries every item, then throws the first
  /// [SecureStoreException]. The secret registry keeps its entries.
  Future<void> deleteUndeclared(
    String pluginId, {
    Iterable<String> droppedKeys = const [],
    Iterable<String> alsoKeys = const [],
  }) async {
    _checkPluginId(pluginId);
    if (declarations(pluginId) == null) return;
    final declared = _declaredSecretKeys(pluginId).toSet();
    final keys = <String>{
      for (final k in droppedKeys)
        if (_settingKeyPattern.hasMatch(k) && !declared.contains(k)) k,
      for (final k in alsoKeys)
        if (_settingKeyPattern.hasMatch(k)) k,
    };
    SecureStoreException? failure;
    final prefix = secretSettingPrefix(pluginId);
    try {
      final listed = await _store.keysWithPrefix(prefix);
      for (final name in listed ?? const <String>{}) {
        final key = name.substring(prefix.length);
        if (_settingKeyPattern.hasMatch(key) && !declared.contains(key)) {
          keys.add(key);
        }
      }
    } on SecureStoreException catch (e) {
      if (e.failure != SecureStoreFailure.corrupt) failure = e;
    }
    for (final key in keys) {
      try {
        await _store.delete(secretSettingItemKey(pluginId, key));
      } on SecureStoreException catch (e) {
        failure ??= e;
      }
    }
    if (failure != null) throw failure;
  }

  /// Registers every secret setting value [pluginId] has with the secret
  /// registry, so a value the plugin cached elsewhere and logs before
  /// reading it again is still hidden. Awaited before the plugin's runtime
  /// loads (`PluginScheduler.beforeLoad`). Never throws: a locked or
  /// unavailable keystore leaves nothing to register (the plugin cannot
  /// read the values either).
  Future<void> preloadSecrets(String pluginId) async {
    if (!_pluginIdPattern.hasMatch(pluginId)) return;
    for (final key in _declaredSecretKeys(pluginId)) {
      try {
        await read(pluginId, key);
      } on Object {
        return;
      }
    }
  }

  List<String> _declaredSecretKeys(String pluginId) => [
    for (final f in declarations(pluginId) ?? const <SettingField>[])
      if (f.type == SettingType.secret) f.key,
  ];

  void _checkPluginId(String pluginId) {
    if (!_pluginIdPattern.hasMatch(pluginId)) {
      throw SecretSettingRejected(
        pluginId,
        '',
        SecretSettingProblem.malformedName,
      );
    }
  }

  void _checkName(String pluginId, String key) {
    _checkPluginId(pluginId);
    if (!_settingKeyPattern.hasMatch(key) ||
        key.length > ManifestLimits.settingKeyMaxLength) {
      throw SecretSettingRejected(
        pluginId,
        key,
        SecretSettingProblem.malformedName,
      );
    }
  }

  void _checkDeclared(String pluginId, String key) {
    _checkName(pluginId, key);
    if (!isSecretSetting(pluginId, key)) {
      throw SecretSettingRejected(
        pluginId,
        key,
        SecretSettingProblem.notDeclared,
      );
    }
  }

  /// Never shows a value.
  @override
  String toString() => 'SecretSettingsStore()';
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
