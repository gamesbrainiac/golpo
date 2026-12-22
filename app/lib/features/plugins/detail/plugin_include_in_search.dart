import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/plugins/detail/plugin_settings_text.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo/features/search/search_providers.dart';
import 'package:golpo/features/search/search_text.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the "Include in search" row of [pluginId].
ValueKey<String> pluginIncludeInSearchRowKey(String pluginId) =>
    ValueKey('plugin-include-in-search:$pluginId');

/// Whether the plugin's detail screen shows the "Include in search" row: only
/// for a plugin with the `search` or the `texts` capability.
bool showsIncludeInSearch(InstalledPluginView plugin) =>
    plugin.capabilities.contains(PluginCapability.search) ||
    plugin.capabilities.contains(PluginCapability.texts);

/// The "Include in search" switch of a plugin's detail screen. It reads and
/// writes the same [SearchPreferences] as the sources sheet (one choice per
/// plugin id), so the two agree; a change applies to the next query.
class PluginIncludeInSearchRow extends ConsumerStatefulWidget {
  const PluginIncludeInSearchRow({super.key, required this.plugin});

  final InstalledPluginView plugin;

  @override
  ConsumerState<PluginIncludeInSearchRow> createState() =>
      _PluginIncludeInSearchRowState();
}

class _PluginIncludeInSearchRowState
    extends ConsumerState<PluginIncludeInSearchRow> {
  Future<void> _set(SearchPreferences prefs, bool on) async {
    await prefs.setIncluded(widget.plugin.pluginId, on);
    // Reload the shared choice so every screen watching it (the sources
    // sheet, the other plugin screens) rebuilds with the saved value.
    ref.invalidate(searchPreferencesProvider);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final id = widget.plugin.pluginId;
    final prefs = ref.watch(searchPreferencesProvider).value;
    final included = prefs?.isIncluded(id) ?? true;
    final onChanged = prefs == null ? null : (bool on) => _set(prefs, on);
    return Semantics(
      container: true,
      label: SearchScreenText.includeLabel(widget.plugin.name),
      toggled: included,
      enabled: onChanged != null,
      excludeSemantics: true,
      onTap: onChanged == null ? null : () => onChanged(!included),
      child: ConstrainedBox(
        key: pluginIncludeInSearchRowKey(id),
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            Expanded(
              child: Text(
                includeInSearchLabel,
                style: theme.textTheme.bodyLarge,
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              child: Switch(value: included, onChanged: onChanged),
            ),
          ],
        ),
      ),
    );
  }
}
