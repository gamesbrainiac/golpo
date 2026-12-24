import 'package:golpo/features/plugins/host/host_plugin_port.dart';
import 'package:golpo/features/plugins/providers/plugin_settings_port.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// The secret side of a settings port over the host's real
/// [SecretSettingsStore] on the in-memory keychain fake, so a test sees the
/// same trimming, refusals and key names as the app.
class FakeSecretSettings {
  FakeSecretSettings(List<SettingField>? Function(String pluginId) declared)
    : this._(
        (id) => declared(id.substring(_idPrefix.length)),
        InMemorySecureKeyValueStore(),
      );

  // The host requires a dotted reverse-domain plugin id; scenario plugins
  // have plain ids, so the fake files them under this prefix.
  static const _idPrefix = 'org.test.';

  /// The id the host's store knows [scenarioId] by.
  static String hostId(String scenarioId) => '$_idPrefix$scenarioId';

  FakeSecretSettings._(
    List<SettingField>? Function(String pluginId) declared,
    this.keychain,
  ) : secrets = SecretSettingsStore(
        store: keychain,
        secrets: InMemorySecretRegistry(),
        declarations: declared,
      );

  /// One keychain per fake, as one device has one keychain.
  final InMemorySecureKeyValueStore keychain;
  final SecretSettingsStore secrets;

  Future<bool> isSet(String pluginId, String key) =>
      secrets.isSet(hostId(pluginId), key);

  /// What the plugin's `host.settings.secret(key)` reads.
  Future<String?> read(String pluginId, String key) =>
      secrets.read(hostId(pluginId), key);

  /// The keychain item name of [key].
  String itemName(String pluginId, String key) =>
      secretSettingItemKey(hostId(pluginId), key);

  Future<SecretWriteStatus> write(String pluginId, String key, String value) =>
      secretStatusOf(() => secrets.write(hostId(pluginId), key, value));

  Future<SecretWriteStatus> remove(String pluginId, String key) =>
      secretStatusOf(() => secrets.delete(hostId(pluginId), key));
}
