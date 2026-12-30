import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/plugins/add/install_sources.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo/features/plugins/providers/plugin_providers.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Keys of the parts, for tests.
const offeredPluginsKey = ValueKey('offered-plugins');
const offeredPluginMessageKey = ValueKey('offered-plugin-message');

/// Key of the entry of the offered plugin [pluginId].
ValueKey<String> offeredEntryKey(String pluginId) =>
    ValueKey('offered-entry-$pluginId');

/// Key of the spoken part (name, sentence and state) of an entry.
ValueKey<String> offeredInfoKey(String pluginId) =>
    ValueKey('offered-info-$pluginId');

/// Key of the Install button of an entry.
ValueKey<String> offeredInstallKey(String pluginId) =>
    ValueKey('offered-install-$pluginId');

/// Key of the line that says an entry could not be installed.
ValueKey<String> offeredProblemKey(String pluginId) =>
    ValueKey('offered-problem-$pluginId');

const offeredPluginsHeading = 'Plugins from Golpo';

/// The heading below the built-in plugins, over those that Golpo has but does
/// not install by itself.
const moreOfferedPluginsHeading = 'More plugins from Golpo';
const offeredPluginsEmpty = 'There are no plugins from Golpo in this version.';
const offeredInstallLabel = 'Install';
const offeredInstalledLabel = 'Installed';
const offeredNotInstalledLabel = 'Not installed';

/// Said after [name] was installed.
String offeredInstalledMessage(String name) => '$name is installed';

/// Shown in the entry of [name] when its install failed or was refused.
String offeredProblemMessage(String name) =>
    '$name could not be installed. Nothing was changed.';

/// What a screen reader says for the entry [e], apart from its button.
String offeredSpoken(BuiltInPluginEntry e) {
  final state = e.status == BuiltInStatus.installed
      ? offeredInstalledLabel
      : offeredNotInstalledLabel;
  return [
    e.name,
    if (e.description.isNotEmpty) e.description,
    state,
  ].join('\n');
}

const double _minTarget = 48;

/// The button stands beside the text from this width on (at normal text size),
/// below it otherwise.
const double _sideBySideWidth = 480;

/// "Plugins from Golpo" (open-store-plugins design D4): what each plugin the
/// app ships does, and an Install button while it is not installed. Shown
/// where the app offers its plugins instead of installing them
/// ([bundledPluginsOfferedProvider]), and, under [moreOfferedPluginsHeading],
/// for a plugin that the app never installs by itself.
///
/// Installing goes through the host and the normal consent sheet. One install
/// runs at a time, because only one sheet can be open; one that is cancelled
/// or fails leaves the other entries as they were.
class OfferedPlugins extends ConsumerStatefulWidget {
  const OfferedPlugins({
    required this.entries,
    this.heading = offeredPluginsHeading,
    super.key,
  });

  final List<BuiltInPluginEntry> entries;
  final String heading;

  @override
  ConsumerState<OfferedPlugins> createState() => _OfferedPluginsState();
}

class _OfferedPluginsState extends ConsumerState<OfferedPlugins> {
  /// The entries whose last install failed.
  final _problems = <String>{};

  Future<void> _install(BuiltInPluginEntry entry) async {
    // Kept from before the wait: the first install replaces the empty
    // Plugins screen, and this widget with it.
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _problems.remove(entry.pluginId));
    final outcome = await ref
        .read(pluginActionsProvider.notifier)
        .installOffered(
          entry.pluginId,
          consent: ref.read(pluginConsentHookProvider),
        );
    switch (outcome) {
      case OfferedInstallOutcome.installed:
        messenger
          ?..removeCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              key: offeredPluginMessageKey,
              content: Text(offeredInstalledMessage(entry.name)),
              duration: const Duration(seconds: 8),
              showCloseIcon: true,
            ),
          );
      case OfferedInstallOutcome.cancelled:
        break;
      case OfferedInstallOutcome.failed:
        if (mounted) setState(() => _problems.add(entry.pluginId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final running = ref.watch(pluginActionsProvider);
    final busy = widget.entries.any((e) => running.contains(e.pluginId));
    return Column(
      key: offeredPluginsKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: GolpoSpacing.xl),
          child: Semantics(
            header: true,
            child: Text(widget.heading, style: theme.textTheme.titleMedium),
          ),
        ),
        if (widget.entries.isEmpty)
          Text(
            offeredPluginsEmpty,
            style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted),
          )
        else
          DecoratedBox(
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(GolpoSpacing.xxl),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, e) in widget.entries.indexed) ...[
                  if (i > 0) Divider(height: 1, color: palette.divider),
                  _OfferedEntry(
                    entry: e,
                    problem: _problems.contains(e.pluginId),
                    onInstall: busy ? null : () => unawaited(_install(e)),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _OfferedEntry extends StatelessWidget {
  const _OfferedEntry({
    required this.entry,
    required this.problem,
    required this.onInstall,
  });

  final BuiltInPluginEntry entry;
  final bool problem;

  /// Null while an install is running.
  final VoidCallback? onInstall;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final installed = entry.status == BuiltInStatus.installed;
    final info = Semantics(
      key: offeredInfoKey(entry.pluginId),
      container: true,
      excludeSemantics: true,
      label: offeredSpoken(entry),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(entry.name, style: theme.textTheme.titleSmall),
          if (entry.description.isNotEmpty)
            Text(
              entry.description,
              style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted),
            ),
          if (installed)
            Text(offeredInstalledLabel, style: theme.textTheme.bodyMedium),
        ],
      ),
    );
    final button = installed
        ? null
        : FilledButton(
            key: offeredInstallKey(entry.pluginId),
            style: FilledButton.styleFrom(
              minimumSize: const Size(_minTarget, _minTarget),
            ),
            onPressed: onInstall,
            child: Text(
              offeredInstallLabel,
              semanticsLabel: '$offeredInstallLabel ${entry.name}',
            ),
          );
    return Padding(
      key: offeredEntryKey(entry.pluginId),
      padding: const EdgeInsets.symmetric(
        vertical: GolpoSpacing.lg,
        horizontal: GolpoSpacing.xl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              if (button == null) return info;
              final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
              if (constraints.maxWidth >= _sideBySideWidth * scale) {
                return Row(
                  children: [
                    Expanded(child: info),
                    const SizedBox(width: GolpoSpacing.xl),
                    button,
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  info,
                  const SizedBox(height: GolpoSpacing.md),
                  button,
                ],
              );
            },
          ),
          if (problem)
            Padding(
              padding: const EdgeInsets.only(top: GolpoSpacing.md),
              child: Semantics(
                container: true,
                liveRegion: true,
                child: Text(
                  offeredProblemMessage(entry.name),
                  key: offeredProblemKey(entry.pluginId),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
