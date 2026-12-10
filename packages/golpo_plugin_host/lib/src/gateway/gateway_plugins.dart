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
  });

  /// The facts of a verified [manifest]. [enabled] is the user's switch.
  factory GatewayPlugin.fromManifest(
    PluginManifest manifest, {
    bool enabled = true,
  }) => GatewayPlugin(
    pluginId: manifest.id,
    capabilities: Set.unmodifiable(manifest.capabilities),
    allowlist: DomainAllowlist.fromManifest(manifest),
    enabled: enabled,
  );

  final String pluginId;

  /// The declared capabilities.
  final Set<PluginCapability> capabilities;

  /// The manifest's network allowlist: file, sample and cover URLs in
  /// results must match it.
  final DomainAllowlist allowlist;

  /// False while the user has disabled the plugin.
  final bool enabled;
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
