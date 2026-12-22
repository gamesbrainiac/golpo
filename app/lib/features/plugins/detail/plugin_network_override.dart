import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/downloads/network_settings_providers.dart';
import 'package:golpo/features/downloads/network_settings_text.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the choice [mode] of [pluginId]'s download network override.
ValueKey<String> pluginNetworkOptionKey(String pluginId, NetworkMode mode) =>
    ValueKey('plugin-network:$pluginId:${mode.name}');

/// Whether the detail screen shows the override: only for a plugin that can
/// supply downloads (the `source` capability).
bool showsNetworkOverride(InstalledPluginView plugin) =>
    plugin.capabilities.contains(PluginCapability.source);

/// The download network override of a plugin: "Use global setting", "Wi-Fi
/// only" or "Any network", one choice at a time. The default is not stored.
class PluginNetworkOverrideRow extends ConsumerStatefulWidget {
  const PluginNetworkOverrideRow({super.key, required this.plugin});

  final InstalledPluginView plugin;

  @override
  ConsumerState<PluginNetworkOverrideRow> createState() =>
      _PluginNetworkOverrideRowState();
}

class _PluginNetworkOverrideRowState
    extends ConsumerState<PluginNetworkOverrideRow> {
  Future<void> _select(NetworkMode mode) async {
    final settings = ref.read(downloadNetworkSettingsProvider).value;
    if (settings == null) return;
    await settings.setMode(widget.plugin.pluginId, mode);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final id = widget.plugin.pluginId;
    final settings = ref.watch(downloadNetworkSettingsProvider).value;
    final current = settings?.modeOf(id) ?? NetworkMode.inherit;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            networkOverrideHeading,
            style: theme.textTheme.titleMedium,
          ),
        ),
        Text(networkOverrideExplanation, style: theme.textTheme.bodySmall),
        for (final mode in NetworkMode.values)
          Builder(
            builder: (context) {
              final onTap = settings == null
                  ? null
                  : () => unawaited(_select(mode));
              return Semantics(
                button: true,
                inMutuallyExclusiveGroup: true,
                selected: mode == current,
                enabled: onTap != null,
                label: networkModeLabel(widget.plugin.name, mode),
                excludeSemantics: true,
                onTap: onTap,
                child: InkWell(
                  key: pluginNetworkOptionKey(id, mode),
                  onTap: onTap,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Row(
                      children: [
                        Expanded(child: Text(networkModeText(mode))),
                        if (mode == current) const Icon(Icons.check),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}
