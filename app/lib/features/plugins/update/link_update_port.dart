/// The update seam of the plugin screens (task 6.14 of add-plugin-runtime;
/// plugin-management spec, "Updates for plugins installed from a link").
///
/// It sits beside [PluginHostPort] and is optional: the production port
/// (`DeferredPluginHostPort`) implements it, and a screen test that fakes
/// only [PluginHostPort] simply shows no update controls (the providers in
/// `link_update_providers.dart` look for it with an `is` test). In a store
/// build [PluginUpdatePort.updateInfo] holds only built-in plugins whose newer
/// version waits for the user's approval.
library;

import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// Where a plugin's updates come from, as the screens need to know.
enum PluginUpdateKind {
  /// Installed from a repository or a package link: it can be checked.
  link,

  /// Installed from a file: updates are installed by hand.
  byHand,

  /// A built-in plugin whose newer version came with the app and asks for new
  /// access. Nothing is checked or downloaded; it exists in every edition.
  bundled,
}

/// What is known about the updates of one plugin.
final class PluginUpdateInfo {
  const PluginUpdateInfo({
    required this.pluginId,
    required this.kind,
    this.checksOn = true,
    this.availableVersion,
    this.fullConsent = false,
  });

  final String pluginId;
  final PluginUpdateKind kind;

  /// The per-plugin "Check for updates" switch.
  final bool checksOn;

  /// The newer version found by the last check, when there is one.
  final String? availableVersion;

  /// Whether Update asks for full consent again (unsigned plugin).
  final bool fullConsent;

  bool get updateAvailable => availableVersion != null;

  @override
  bool operator ==(Object other) =>
      other is PluginUpdateInfo &&
      other.pluginId == pluginId &&
      other.kind == kind &&
      other.checksOn == checksOn &&
      other.availableVersion == availableVersion &&
      other.fullConsent == fullConsent;

  @override
  int get hashCode =>
      Object.hash(pluginId, kind, checksOn, availableVersion, fullConsent);
}

/// What a check started by hand found, in words for the user.
final class PluginUpdateCheckResult {
  const PluginUpdateCheckResult(this.message, {this.updateAvailable = false});

  final String message;
  final bool updateAvailable;
}

/// What tapping Update did, in words for the user.
final class PluginUpdateApplyResult {
  const PluginUpdateApplyResult(this.message, {this.updated = false});

  final String message;
  final bool updated;
}

abstract interface class PluginUpdatePort {
  /// Fires when what [updateInfo] answers may have changed.
  Stream<void> get updateChanges;

  /// Update facts for every installed plugin that is installed from a link
  /// or a file (none in a store build), and for a built-in plugin whose newer
  /// version waits for the user's approval.
  Future<Map<String, PluginUpdateInfo>> updateInfo();

  /// "Check for updates": a check started by hand, asking the plugin's
  /// source now.
  Future<PluginUpdateCheckResult> checkForUpdates(String pluginId);

  /// The host's own schedule (at most once a day per plugin, Wi-Fi only).
  Future<void> checkScheduled();

  /// The per-plugin switch. Returns whether the plugin exists.
  Future<bool> setUpdateChecks(String pluginId, {required bool enabled});

  /// Update: reads the source afresh (a built-in plugin's comes from the app) and goes through [consent] (the
  /// permission change screen, or the full consent screen for an unsigned
  /// plugin) before anything is replaced.
  Future<PluginUpdateApplyResult> applyUpdate(
    String pluginId,
    ConsentHook consent,
  );
}
