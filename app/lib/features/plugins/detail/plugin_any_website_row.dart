import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/plugins/detail/plugin_any_website_dialog.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_text.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo/features/plugins/providers/plugin_providers.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the switch "Allow any website".
const accessAllowAnyWebsiteKey = ValueKey('plugin-access-allow-any-website');

/// The switch "Allow any website" of a plugin that lists its websites
/// (allow-any-host design D12). Turning it on asks first and changes nothing
/// until the user confirms; turning it off asks nothing. What it shows is
/// what the host stored, never what was tapped.
class PluginAnyWebsiteRow extends ConsumerStatefulWidget {
  const PluginAnyWebsiteRow({super.key, required this.plugin});

  final InstalledPluginView plugin;

  @override
  ConsumerState<PluginAnyWebsiteRow> createState() =>
      _PluginAnyWebsiteRowState();
}

class _PluginAnyWebsiteRowState extends ConsumerState<PluginAnyWebsiteRow> {
  Future<void> _set(bool on) async {
    final p = widget.plugin;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (on) {
      final confirmed = await confirmAnyWebsite(
        context,
        name: p.name,
        keys: p.holdsKeys,
      );
      if (!confirmed || !mounted) return;
    }
    final done = await ref
        .read(pluginActionsProvider.notifier)
        .setAnyWebsite(p.pluginId, allowed: on);
    if (done) return;
    messenger
      ?..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(allowAnyWebsiteFailedText(p.name))),
      );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final p = widget.plugin;
    final on = p.anyWebsiteAllowed;
    final busy = ref.watch(pluginActionsProvider).contains(p.pluginId);
    final onChanged = busy ? null : (bool v) => unawaited(_set(v));
    return Semantics(
      container: true,
      label: '$allowAnyWebsiteLabel. $allowAnyWebsiteHint',
      toggled: on,
      enabled: !busy,
      excludeSemantics: true,
      onTap: busy ? null : () => unawaited(_set(!on)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: GolpoSpacing.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      allowAnyWebsiteLabel,
                      style: theme.textTheme.bodyMedium,
                    ),
                    Text(
                      allowAnyWebsiteHint,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: palette.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: GolpoSpacing.md),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              child: Switch(
                key: accessAllowAnyWebsiteKey,
                value: on,
                onChanged: onChanged,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
