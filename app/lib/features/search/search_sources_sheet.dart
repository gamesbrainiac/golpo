import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo/features/plugins/providers/plugin_providers.dart';
import 'package:golpo/features/search/search_providers.dart';
import 'package:golpo/features/search/search_text.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the sources sheet.
const searchSourcesSheetKey = ValueKey('search-sources-sheet');

/// Key of the privacy note.
const searchPrivacyNoteKey = ValueKey('search-privacy-note');

/// Key of the include toggle of [pluginId].
ValueKey<String> searchSourceToggleKey(String pluginId) =>
    ValueKey('search-source-toggle:$pluginId');

/// Key of the domains line of [pluginId].
ValueKey<String> searchSourceDomainsKey(String pluginId) =>
    ValueKey('search-source-domains:$pluginId');

/// Key of the "Searches free texts" line of [pluginId].
ValueKey<String> searchSourceTextsKey(String pluginId) =>
    ValueKey('search-source-texts:$pluginId');

/// Opens the sources sheet over the Search tab.
Future<void> showSearchSourcesSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const SearchSourcesSheet(),
    );

/// The sources sheet: every plugin that can search (or search texts) with the
/// domains it declares and an "Include in search" switch persisted through
/// [SearchPreferences], and the privacy note. A change applies to the next
/// query.
class SearchSourcesSheet extends ConsumerStatefulWidget {
  const SearchSourcesSheet({super.key});

  @override
  ConsumerState<SearchSourcesSheet> createState() => _SearchSourcesSheetState();
}

class _SearchSourcesSheetState extends ConsumerState<SearchSourcesSheet> {
  Future<void> _set(SearchPreferences prefs, String id, bool on) async {
    await prefs.setIncluded(id, on);
    // Reload the shared choice so the plugin screens watching it follow.
    ref.invalidate(searchPreferencesProvider);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final plugins = [
      for (final p
          in ref.watch(installedPluginsProvider).value ??
              const <InstalledPluginView>[])
        if (p.state.isEnabled &&
            (p.capabilities.contains(PluginCapability.search) ||
                p.capabilities.contains(PluginCapability.texts)))
          p,
    ];
    final prefs = ref.watch(searchPreferencesProvider).value;
    return SafeArea(
      child: SingleChildScrollView(
        key: searchSourcesSheetKey,
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                SearchScreenText.sourcesTitle,
                style: theme.textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              SearchScreenText.privacyNote,
              key: searchPrivacyNoteKey,
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            if (plugins.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text(SearchScreenText.noSearchPlugins),
              ),
            for (final p in plugins)
              _SourceRow(
                plugin: p,
                included: prefs?.isIncluded(p.pluginId) ?? true,
                onChanged: prefs == null
                    ? null
                    : (on) => unawaited(_set(prefs, p.pluginId, on)),
              ),
          ],
        ),
      ),
    );
  }
}

class _SourceRow extends StatelessWidget {
  const _SourceRow({
    required this.plugin,
    required this.included,
    required this.onChanged,
  });

  final InstalledPluginView plugin;
  final bool included;
  final void Function(bool on)? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(plugin.name, style: theme.textTheme.titleMedium),
                if (plugin.capabilities.contains(PluginCapability.texts))
                  Text(
                    SearchScreenText.textsLine,
                    key: searchSourceTextsKey(plugin.pluginId),
                    style: theme.textTheme.bodySmall,
                  ),
                Text(
                  SearchScreenText.domainsLine(
                    plugin.networkDomains,
                    anyWebsiteByUser: plugin.anyWebsiteByUser,
                  ),
                  key: searchSourceDomainsKey(plugin.pluginId),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        Semantics(
          container: true,
          label: SearchScreenText.includeLabel(plugin.name),
          toggled: included,
          enabled: onChanged != null,
          excludeSemantics: true,
          onTap: onChanged == null ? null : () => onChanged!(!included),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            child: Switch(
              key: searchSourceToggleKey(plugin.pluginId),
              value: included,
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    );
  }
}
