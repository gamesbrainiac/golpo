/// Secret setting values across an update (add-librivox-debrid task 1.5,
/// design D1: "An update deletes the values of secret keys the new manifest
/// no longer declares, or whose type changed").
///
/// After an applied update, for the settings of the OLD manifest and the
/// NEW one:
///
/// * a `secret` key the new manifest drops, or declares with another type:
///   its keychain value is deleted;
/// * a `secret` key kept as `secret`: untouched (the listener's key stays);
/// * a key that was not secret and is `secret` now: the old ordinary value
///   is deleted from `plugin_settings` (it must never become the secret, and
///   would otherwise reappear if the key were retyped again) and any keychain
///   item under the name is deleted, so the secret starts unset.
///
/// The hook never touches the secret registry: redaction entries stay until
/// the process ends (the old runtime and in-flight entries may still hold
/// the value). Every deletion is tried even when another fails; the hook
/// then throws the first keychain failure, so the update stays committed and
/// `Updated.failedHooks` names [updateStepSecretSettings]. The values left
/// are unreadable (not declared as secret), and are deleted again by the
/// next update of the plugin or the next time its runtime loads
/// (`SecretSettingsStore.deleteUndeclared`).
library;

import 'package:golpo_core/golpo_core.dart';

import '../services/library_plugin_settings_store.dart';
import '../services/secret_settings_store.dart';
import 'update.dart';

/// The name of the hook in `Updated.failedHooks`.
const String updateStepSecretSettings = 'secret-settings';

Set<String> _secretKeys(PluginManifest m) => {
  for (final f in m.settings)
    if (f.type == SettingType.secret) f.key,
};

/// The update hook described in the library documentation. Add it after
/// the hook that refreshes the plugin state, so the new manifest is the one
/// the store's declarations see.
PluginUpdateHook secretSettingsUpdateHook({
  required SecretSettingsStore secretSettings,
  required LibraryPluginSettingsStore settings,
}) => PluginUpdateHook(updateStepSecretSettings, (event) async {
  final id = event.pluginId;
  final before = event.previous.manifest;
  final after = event.plugin.manifest;
  final oldSecrets = _secretKeys(before);
  final newSecrets = _secretKeys(after);
  final becameSecret = {
    for (final f in before.settings)
      if (f.type != SettingType.secret && newSecrets.contains(f.key)) f.key,
  };
  Object? failure;
  try {
    await settings.deleteKeys(id, becameSecret);
  } on Object catch (e) {
    failure = e;
  }
  try {
    await secretSettings.deleteUndeclared(
      id,
      droppedKeys: oldSecrets.difference(newSecrets),
      alsoKeys: becameSecret,
    );
  } on Object catch (e) {
    failure ??= e;
  }
  if (failure != null) throw failure;
});
