/// What the gateway needs to know about each installed plugin.
library;

import 'package:golpo_core/golpo_core.dart';

/// The facts of one installed plugin the gateway gates and validates with.
final class GatewayPlugin {
  const GatewayPlugin({
    required this.pluginId,
    required this.capabilities,
    required this.allowlist,
    this.enabled = true,
    this.disabledReason,
    this.apiVersion = const ApiVersion(1, 0),
    this.enumOptionLabels = const {},
  });

  /// The facts of a verified [manifest]. [enabled] is the user's switch.
  /// [allowlist] is the list in force, `InstalledPlugin.allowlist`; without
  /// it the plugin may contact only what the manifest declares.
  factory GatewayPlugin.fromManifest(
    PluginManifest manifest, {
    DomainAllowlist? allowlist,
    bool enabled = true,
    String? disabledReason,
  }) => GatewayPlugin(
    pluginId: manifest.id,
    capabilities: Set.unmodifiable(manifest.capabilities),
    allowlist: allowlist ?? DomainAllowlist.fromManifest(manifest),
    enabled: enabled,
    disabledReason: disabledReason,
    apiVersion: manifest.apiVersion,
    enumOptionLabels: Set.unmodifiable({
      for (final field in manifest.settings)
        if (field.type == SettingType.enumeration)
          for (final option in field.options) option.label,
    }),
  );

  final String pluginId;

  /// The declared capabilities.
  final Set<PluginCapability> capabilities;

  /// The network allowlist in force: file, sample and cover URLs in results
  /// must match it.
  final DomainAllowlist allowlist;

  /// False while the plugin must not be called: the user disabled it, or
  /// its state forbids it (`PluginStateService`).
  final bool enabled;

  /// Why a plugin that is not [enabled] is refused, as the gateway error's
  /// `reason`: null for the user's own switch, otherwise `needs-update` or
  /// `damaged` (revocation adds its own).
  final String? disabledReason;

  /// The manifest's declared `apiVersion`. Members of a later minor are
  /// dropped from what the plugin returns (host API 1.2: the `preparing`
  /// detail). The default, 1.0, keeps nothing of a later minor.
  final ApiVersion apiVersion;

  /// Every `label` of an option of the manifest's `enum` settings, exactly
  /// as written: the only words a `preparing.provider` may be (design D15).
  final Set<String> enumOptionLabels;
}

/// Where the gateway looks plugins up on every call (so an update or a
/// disable takes effect at once). The app implements it over the installed
/// plugin store; [GatewayPluginTable] is a plain in-memory one.
abstract interface class GatewayPluginDirectory {
  /// The installed plugin [pluginId], or null.
  GatewayPlugin? plugin(String pluginId);
}

/// A mutable in-memory [GatewayPluginDirectory].
final class GatewayPluginTable implements GatewayPluginDirectory {
  final _plugins = <String, GatewayPlugin>{};

  @override
  GatewayPlugin? plugin(String pluginId) => _plugins[pluginId];

  /// Adds or replaces a plugin.
  void put(GatewayPlugin plugin) => _plugins[plugin.pluginId] = plugin;

  /// Forgets a plugin.
  void remove(String pluginId) => _plugins.remove(pluginId);
}
