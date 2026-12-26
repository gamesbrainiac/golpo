import 'dart:io';

import 'package:golpo/features/plugins/list/plugin_list_text.dart';
import 'package:golpo/features/plugins/progress_sync_visibility.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo/features/plugins/update/link_update_text.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Smallest target on Android (the stricter of 44 pt and 48 dp).
const double _minTarget = 48;

/// Size of the icon tile.
const double pluginIconSize = 44;

/// Key of the row of [pluginId].
ValueKey<String> pluginRowKey(String pluginId) =>
    ValueKey('plugin-row-$pluginId');

/// Key of the enable switch (or its progress indicator) of [pluginId].
ValueKey<String> pluginToggleKey(String pluginId) =>
    ValueKey('plugin-toggle-$pluginId');

/// Key of the progress indicator that replaces the switch while an action runs.
ValueKey<String> pluginToggleBusyKey(String pluginId) =>
    ValueKey('plugin-toggle-busy-$pluginId');

/// Key of the info part of the row (the tap target that opens the detail).
ValueKey<String> pluginInfoKey(String pluginId) =>
    ValueKey('plugin-info-$pluginId');

/// Key of the trust badge of [pluginId].
ValueKey<String> pluginTrustKey(String pluginId) =>
    ValueKey('plugin-trust-$pluginId');

/// Key of the status text of [pluginId].
ValueKey<String> pluginStatusKey(String pluginId) =>
    ValueKey('plugin-status-$pluginId');

/// Key of the "Update available" label of [pluginId] (list row).
ValueKey<String> pluginUpdateAvailableKey(String pluginId) =>
    ValueKey('plugin-update-available-$pluginId');

/// Key of the capability chip [capability] of [pluginId].
ValueKey<String> pluginChipKey(String pluginId, PluginCapability capability) =>
    ValueKey('plugin-chip-$pluginId-${capability.wireName}');

/// Key of the icon tile of [pluginId].
ValueKey<String> pluginIconKey(String pluginId) =>
    ValueKey('plugin-icon-$pluginId');

/// One installed plugin in the list: icon, name, version and publisher,
/// trust badge, status, capability chips, and the enable switch.
///
/// The info part (name to status) is one screen-reader node announcing name,
/// trust level and state, and opens the detail screen. Each capability chip
/// and the switch are their own nodes.
class PluginRow extends StatelessWidget {
  const PluginRow({
    super.key,
    required this.plugin,
    required this.busy,
    required this.onOpen,
    required this.onToggle,
    this.alert,
    this.updateAvailable = false,
    this.showProgressSync = progressSyncAvailable,
  });

  final InstalledPluginView plugin;

  /// Whether the progress sync chip is shown (see `progress_sync_visibility`).
  final bool showProgressSync;

  /// A newer version was found for this link-installed plugin (task 6.14).
  final bool updateAvailable;

  /// The newest unacknowledged credit alert of this plugin, if any.
  final CreditAlertView? alert;

  /// An enable or disable is running: the switch shows progress.
  final bool busy;
  final VoidCallback onOpen;

  /// The new switch position.
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final p = plugin;
    final shownCapabilities = [
      for (final c in orderedCapabilities(p.capabilities))
        if (isCapabilityShown(c, progressSyncShown: showProgressSync)) c,
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(
        vertical: GolpoSpacing.lg,
        horizontal: GolpoSpacing.xl,
      ),
      child: Row(
        key: pluginRowKey(p.pluginId),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: GolpoSpacing.xxs),
            child: PluginIcon(
              key: pluginIconKey(p.pluginId),
              name: p.name,
              iconPath: p.iconPath,
            ),
          ),
          const SizedBox(width: GolpoSpacing.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Info(
                  plugin: p,
                  alert: alert,
                  onOpen: onOpen,
                  updateAvailable: updateAvailable,
                ),
                if (shownCapabilities.isNotEmpty) ...[
                  const SizedBox(height: GolpoSpacing.md),
                  Wrap(
                    spacing: GolpoSpacing.sm,
                    runSpacing: GolpoSpacing.sm,
                    children: [
                      for (final c in shownCapabilities)
                        CapabilityChip(
                          key: pluginChipKey(p.pluginId, c),
                          capability: c,
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: GolpoSpacing.xs),
          _Toggle(plugin: p, busy: busy, onToggle: onToggle),
        ],
      ),
    );
  }
}

class _Info extends StatelessWidget {
  const _Info({
    required this.plugin,
    required this.onOpen,
    this.alert,
    this.updateAvailable = false,
  });

  final bool updateAvailable;
  final InstalledPluginView plugin;
  final CreditAlertView? alert;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final p = plugin;
    final status = statusOf(p, alert: alert);
    final meta = metaLine(p);
    final statusColor = switch (status.tone) {
      PluginStatusTone.good => palette.positive,
      PluginStatusTone.neutral => palette.muted,
      PluginStatusTone.attention => palette.accent,
      PluginStatusTone.problem => palette.danger,
    };
    return Semantics(
      button: true,
      container: true,
      label: updateAvailable
          ? '${rowSpoken(p, alert: alert)}. $updateAvailableLabel'
          : rowSpoken(p, alert: alert),
      excludeSemantics: true,
      onTap: onOpen,
      child: InkWell(
        key: pluginInfoKey(p.pluginId),
        onTap: onOpen,
        borderRadius: BorderRadius.circular(GolpoSpacing.md),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _minTarget),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                p.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium,
              ),
              if (meta.isNotEmpty)
                Text(
                  meta,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: palette.muted,
                  ),
                ),
              const SizedBox(height: GolpoSpacing.xs),
              TrustBadge(key: pluginTrustKey(p.pluginId), trust: p.trust),
              const SizedBox(height: GolpoSpacing.xs),
              Column(
                key: pluginStatusKey(p.pluginId),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    status.label,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: statusColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (status.detail != null)
                    Text(
                      status.detail!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: palette.muted,
                      ),
                    ),
                ],
              ),
              if (updateAvailable)
                Padding(
                  padding: const EdgeInsets.only(top: GolpoSpacing.xs),
                  child: Row(
                    key: pluginUpdateAvailableKey(p.pluginId),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.system_update_alt,
                        size: 16,
                        color: palette.accent,
                      ),
                      const SizedBox(width: GolpoSpacing.xs),
                      Flexible(
                        child: Text(
                          updateAvailableLabel,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: palette.accent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Toggle extends StatelessWidget {
  const _Toggle({
    required this.plugin,
    required this.busy,
    required this.onToggle,
  });

  final InstalledPluginView plugin;
  final bool busy;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final p = plugin;
    final on = p.state is PluginUiEnabled;
    final usable = canToggle(p.state) && !busy;
    final Widget control = busy
        ? Center(
            child: SizedBox(
              key: pluginToggleBusyKey(p.pluginId),
              width: 24,
              height: 24,
              child: const CircularProgressIndicator(strokeWidth: 2.5),
            ),
          )
        : Switch(
            key: pluginToggleKey(p.pluginId),
            value: on,
            onChanged: usable ? onToggle : null,
          );
    // Reads as "<name>, on" (or off) and is a switch; while busy it is
    // disabled so it cannot be tapped twice.
    return Semantics(
      container: true,
      label: p.name,
      toggled: on,
      enabled: usable,
      excludeSemantics: true,
      onTap: usable ? () => onToggle(!on) : null,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minWidth: _minTarget,
          minHeight: _minTarget,
        ),
        child: control,
      ),
    );
  }
}

/// The plugin's icon, or its first letter on a plain tile when it has no
/// icon or the file cannot be read.
class PluginIcon extends StatelessWidget {
  const PluginIcon({super.key, required this.name, required this.iconPath});

  final String name;
  final String? iconPath;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final path = iconPath;
    final letter = name.trim().isEmpty
        ? '?'
        : String.fromCharCode(name.trim().runes.first).toUpperCase();
    final fallback = ColoredBox(
      color: palette.raised,
      child: Center(
        child: Text(
          letter,
          style: theme.textTheme.titleMedium?.copyWith(color: palette.text),
        ),
      ),
    );
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: pluginIconSize,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(GolpoSpacing.lg),
          child: path == null || path.isEmpty
              ? fallback
              : Image.file(
                  File(path),
                  fit: BoxFit.cover,
                  cacheWidth: (pluginIconSize * 3).round(),
                  errorBuilder: (_, _, _) => fallback,
                ),
        ),
      ),
    );
  }
}

/// The trust badge: "Golpo" for first-party plugins, "Unverified" otherwise.
/// An icon and a word, so colour is never the only difference.
class TrustBadge extends StatelessWidget {
  const TrustBadge({super.key, required this.trust});

  final PluginTrust trust;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final first = trust == PluginTrust.firstParty;
    final color = first ? palette.accent : palette.muted;
    return ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            first ? Icons.verified_outlined : Icons.help_outline,
            size: 16,
            color: color,
          ),
          const SizedBox(width: GolpoSpacing.xs),
          Flexible(
            child: Text(
              trustBadgeLabel(trust),
              style: theme.textTheme.labelMedium?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

/// A small capability label such as "Texts"; read as "Texts capability".
class CapabilityChip extends StatelessWidget {
  const CapabilityChip({super.key, required this.capability});

  final PluginCapability capability;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    return Semantics(
      container: true,
      label: capabilitySpoken(capability),
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: palette.raised,
          borderRadius: BorderRadius.circular(GolpoSpacing.lg),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: GolpoSpacing.lg,
            vertical: GolpoSpacing.xs,
          ),
          child: Text(
            capabilityLabel(capability),
            style: theme.textTheme.labelMedium?.copyWith(
              color: palette.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
