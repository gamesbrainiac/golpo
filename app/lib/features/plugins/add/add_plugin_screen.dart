import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/plugins/add/install_source_controls.dart';
import 'package:golpo/features/plugins/add/offered_plugins.dart';
import 'package:golpo/features/plugins/host/host_plugin_port.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/plugins/list/plugin_list_text.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo/features/plugins/providers/plugin_providers.dart';
import 'package:golpo/shell/placeholder_screen.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo/widgets/covered_scroll.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Keys of the screen's parts, for tests.
const addPluginBackKey = ValueKey('add-plugin-back');
const addPluginBuiltInsKey = ValueKey('add-plugin-built-ins');
const addPluginLoadingKey = ValueKey('add-plugin-loading');
const addPluginErrorKey = ValueKey('add-plugin-error');
const addPluginRestoreKey = ValueKey('add-plugin-restore');
const addPluginLinkAreaKey = ValueKey('add-plugin-link-area');
const addPluginMessageKey = ValueKey('add-plugin-message');

/// Key of the row of the built-in plugin [pluginId].
ValueKey<String> builtInRowKey(String pluginId) =>
    ValueKey('built-in-row-$pluginId');

/// Key of the install-state text of the built-in plugin [pluginId].
ValueKey<String> builtInStatusKey(String pluginId) =>
    ValueKey('built-in-status-$pluginId');

const double _maxContentWidth = 720;
const double _minTarget = 48;

/// The install state of a built-in plugin, in words.
String builtInStatusLabel(BuiltInPluginEntry e) => switch (e.status) {
  BuiltInStatus.installed =>
    e.updateAvailable ? 'Installed, update available' : 'Installed',
  BuiltInStatus.removedByUser => 'Removed',
  BuiltInStatus.available => 'Not installed',
};

/// The line under a built-in plugin's name.
String builtInDetail(BuiltInPluginEntry e) => e.installedVersion != null
    ? 'Version ${e.installedVersion}'
    : 'Version ${e.bundledVersion}';

/// Settings > Plugins > Add plugin.
///
/// Lists the built-in plugins with their install state and offers "Restore
/// built-in plugins"; where the app only offers its plugins
/// ([bundledPluginsOfferedProvider]) it shows [OfferedPlugins] instead.
/// A plugin that only the user installs ([BuiltInPluginEntry.onlyOnRequest])
/// is offered the same way below the built-in ones.
/// Below either, in both editions, comes the link entry area
/// ([AddPluginLinkArea]); there is no registry in v1, so nothing else is
/// offered.
class AddPluginScreen extends ConsumerWidget {
  const AddPluginScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PlaceholderScreen(
      title: 'Add plugin',
      leading: IconButton(
        key: addPluginBackKey,
        tooltip: 'Back',
        icon: const Icon(Icons.arrow_back),
        onPressed: () {
          if (context.canPop()) {
            context.pop();
          } else {
            context.go(pluginsLocation);
          }
        },
      ),
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: _maxContentWidth),
              child: _body(ref),
            ),
          ),
        ),
      ],
    );
  }

  Widget _body(WidgetRef ref) {
    final builtIns = ref.watch(builtInPluginsProvider);
    final list = builtIns.value;
    if (list != null) return _Loaded(builtIns: list);
    if (builtIns.hasError) {
      return _LoadError(
        error: builtIns.error!,
        onRetry: () => ref.invalidate(builtInPluginsProvider),
      );
    }
    return Center(
      child: Semantics(
        label: ref.watch(bundledPluginsOfferedProvider)
            ? 'Loading plugins'
            : 'Loading built-in plugins',
        child: const CircularProgressIndicator(key: addPluginLoadingKey),
      ),
    );
  }
}

class _Loaded extends ConsumerStatefulWidget {
  const _Loaded({required this.builtIns});

  final List<BuiltInPluginEntry> builtIns;

  @override
  ConsumerState<_Loaded> createState() => _LoadedState();
}

class _LoadedState extends ConsumerState<_Loaded> {
  var _restoring = false;

  Future<void> _restore() async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _restoring = true);
    final outcome = await ref
        .read(pluginActionsProvider.notifier)
        .restoreBuiltIns();
    if (mounted) setState(() => _restoring = false);
    messenger
      ?..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: addPluginMessageKey,
          content: Text(restoreOutcomeMessage(outcome)),
          duration: const Duration(seconds: 8),
          showCloseIcon: true,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    return CoveredListView(
      children: [
        if (ref.watch(bundledPluginsOfferedProvider))
          OfferedPlugins(entries: widget.builtIns)
        else
          ..._builtInParts(theme, palette, [
            for (final e in widget.builtIns)
              if (!e.onlyOnRequest) e,
          ]),
        const SizedBox(height: GolpoSpacing.xxl),
        const AddPluginLinkArea(children: [InstallSourceControls()]),
        const SizedBox(height: GolpoSpacing.xxl),
      ],
    );
  }

  List<Widget> _builtInParts(
    ThemeData theme,
    GolpoPalette palette,
    List<BuiltInPluginEntry> builtIns,
  ) => [
    Padding(
      padding: const EdgeInsets.only(bottom: GolpoSpacing.xl),
      child: Semantics(
        header: true,
        child: Text('Built-in plugins', style: theme.textTheme.titleMedium),
      ),
    ),
    if (builtIns.isEmpty)
      Text(
        'This version of Golpo has no built-in plugins.',
        style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted),
      )
    else
      DecoratedBox(
        key: addPluginBuiltInsKey,
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(GolpoSpacing.xxl),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, e) in builtIns.indexed) ...[
              if (i > 0) Divider(height: 1, color: palette.divider),
              _BuiltInRow(entry: e),
            ],
          ],
        ),
      ),
    const SizedBox(height: GolpoSpacing.xl),
    OutlinedButton(
      key: addPluginRestoreKey,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(_minTarget),
      ),
      onPressed: _restoring ? null : () => unawaited(_restore()),
      child: const Text('Restore built-in plugins'),
    ),
    if (builtIns.length < widget.builtIns.length) ...[
      const SizedBox(height: GolpoSpacing.xxl),
      OfferedPlugins(
        heading: moreOfferedPluginsHeading,
        entries: [
          for (final e in widget.builtIns)
            if (e.onlyOnRequest) e,
        ],
      ),
    ],
  ];
}

class _BuiltInRow extends StatelessWidget {
  const _BuiltInRow({required this.entry});

  final BuiltInPluginEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final status = builtInStatusLabel(entry);
    final detail = builtInDetail(entry);
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: '${entry.name}, built-in plugin, $status, $detail',
      child: ConstrainedBox(
        key: builtInRowKey(entry.pluginId),
        constraints: const BoxConstraints(minHeight: _minTarget),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            vertical: GolpoSpacing.lg,
            horizontal: GolpoSpacing.xl,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(entry.name, style: theme.textTheme.titleSmall),
              Text(
                status,
                key: builtInStatusKey(entry.pluginId),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: entry.status == BuiltInStatus.installed
                      ? null
                      : palette.muted,
                ),
              ),
              Text(
                detail,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: palette.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The area for installing a plugin from a link or a file.
///
/// The URL, QR and file entry points (task 6.7, `InstallSourceControls`) are
/// passed as [children] under the heading and the trust warning.
class AddPluginLinkArea extends StatelessWidget {
  const AddPluginLinkArea({super.key, this.children = const []});

  /// The entry points.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    return Column(
      key: addPluginLinkAreaKey,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: GolpoSpacing.md),
          child: Semantics(
            header: true,
            child: Text(
              'Install from a link',
              style: theme.textTheme.titleMedium,
            ),
          ),
        ),
        Text(
          'Plugins from a link are not checked by Golpo. Only add a plugin '
          'from someone you trust; you will see what it can access before '
          'it is installed.',
          style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted),
        ),
        ...children,
      ],
    );
  }
}

class _LoadError extends ConsumerWidget {
  const _LoadError({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final unavailable = pluginHostUnavailableReason(error);
    return CoveredScrollView.box(
      key: addPluginErrorKey,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: GolpoSpacing.huge),
        child: Column(
          children: [
            Semantics(
              header: true,
              child: Text(
                unavailable != null
                    ? pluginsCouldNotStartTitle
                    : ref.watch(bundledPluginsOfferedProvider)
                    ? "Couldn't load the plugins"
                    : "Couldn't load the built-in plugins",
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: GolpoSpacing.md),
            Text(
              unavailable ?? 'Something went wrong reading the plugins.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted),
            ),
            if (unavailable == null) ...[
              const SizedBox(height: GolpoSpacing.xxl),
              FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(_minTarget, _minTarget),
                ),
                onPressed: onRetry,
                child: const Text('Try again'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
