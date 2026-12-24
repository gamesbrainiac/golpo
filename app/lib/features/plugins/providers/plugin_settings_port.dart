import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/plugins/host/host_plugin_port.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';

/// What the store said to a settings write.
enum SettingWriteStatus {
  /// The value is stored (or, for a reset, no stored value remains).
  saved,

  /// The store refused the value (it does not fit the declared setting).
  rejected,

  /// The plugin is not installed any more.
  notInstalled,
}

/// What the secret store said to a secret write or removal. Carries no value.
enum SecretWriteStatus {
  /// Stored (or, for a removal, no stored value remains).
  saved,

  /// The value is empty or only white space.
  blank,

  /// The trimmed value is longer than the manifest limit.
  tooLong,

  /// The value is not valid text.
  invalidText,

  /// The setting is not a declared secret of the plugin.
  notDeclared,

  /// The plugin is not installed any more.
  notInstalled,

  /// The platform keychain is locked or unavailable.
  keychainUnavailable,
}

/// The settings side of the plugin host, as the detail screen sees it.
///
/// A separate port (rather than members of `PluginHostPort`) so the screens
/// that do not touch settings need no change. The declared schema is not
/// here: it comes with the install record (`PluginInstallInfo.settings`).
/// The production adapter (`HostPluginPort`) supplies:
///
/// * [readSettings]: the raw stored values from `PluginSettingsStore.valuesFor`
///   (the screen applies the declared-type and default rules itself, the same
///   ones `PluginSettingsService` applies for `host.settings.get`);
/// * [writeSetting] / [resetSetting]: the write and delete of one
///   `plugin_settings` row. The host's `PluginSettingsStore` is read-only
///   today, so the table write path (and its own validation) is still to be
///   added there; a failing write must throw;
/// * [settingsChanges]: an event after any change of the plugin's stored
///   values, including changes made outside this screen and plugin removal.
abstract interface class PluginSettingsPort {
  /// Fires after the stored values of [pluginId] change. Events carry no
  /// payload; the providers re-read.
  Stream<void> settingsChanges(String pluginId);

  /// The stored values of [pluginId] by key, as stored. May contain keys the
  /// manifest no longer declares and values of an outdated type.
  Future<Map<String, Object?>> readSettings(String pluginId);

  /// Stores [value] (a `String`, `bool` or `int`) as the value of [key].
  /// Throws when the store fails.
  Future<SettingWriteStatus> writeSetting(
    String pluginId,
    String key,
    Object value,
  );

  /// Deletes the stored value of [key], so the declared default applies.
  /// Throws when the store fails.
  Future<SettingWriteStatus> resetSetting(String pluginId, String key);

  /// Whether the secret setting [key] has a value. Never returns the value.
  /// Throws when the keychain fails.
  Future<bool> isSecretSet(String pluginId, String key);

  /// Hands [value] to the host's secret store (the keychain), which trims it.
  /// This is the only path a secret takes: never the `plugin_settings` table.
  /// Never throws: failures come back as a status.
  Future<SecretWriteStatus> writeSecret(
    String pluginId,
    String key,
    String value,
  );

  /// Deletes the keychain entry of the secret setting [key]. Never throws.
  Future<SecretWriteStatus> removeSecret(String pluginId, String key);
}

/// The settings port: [DeferredPluginSettingsPort] over `pluginHostProvider`
/// (design W9). Tests override it with a fake.
final pluginSettingsPortProvider = Provider<PluginSettingsPort>(
  (ref) => DeferredPluginSettingsPort(ref.watch(pluginHostProvider.future)),
);
