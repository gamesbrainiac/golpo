import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/plugins/add/offered_plugins.dart';
import 'package:golpo/features/plugins/host/host_plugin_port.dart';
import 'package:golpo/features/plugins/list/plugin_list_text.dart';
import 'package:golpo/features/plugins/list/plugin_row.dart';
import 'package:golpo/features/plugins/progress_sync_visibility.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo/features/plugins/providers/plugin_providers.dart';
import 'package:golpo/features/plugins/update/link_update_port.dart';
import 'package:golpo/features/plugins/update/link_update_providers.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/placeholder_screen.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo/widgets/covered_scroll.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// The route of the Plugins list, below the Settings tab.
const pluginsRoutePath = 'plugins';

/// The route name of the Plugins list.
const pluginsRouteName = 'plugins';

/// The full path of the Plugins list.
const pluginsLocation = '${AppRoutes.settings}/$pluginsRoutePath';

/// The route (below the list) of the Add plugin screen.
const addPluginRoutePath = 'add';
const addPluginRouteName = 'addPlugin';

/// The route (below the list) of a plugin's detail screen.
const pluginDetailRoutePattern = ':id';
const pluginDetailRouteName = 'pluginDetail';

/// The location of the detail screen of [pluginId].
String pluginDetailLocation(String pluginId) =>
    '$pluginsLocation/${Uri.encodeComponent(pluginId)}';

/// The location of the Add plugin screen.
const addPluginLocation = '$pluginsLocation/$addPluginRoutePath';

/// Keys of the screen's parts, for tests.
const pluginsRowKey = ValueKey('plugins-settings-row');
const pluginsBackKey = ValueKey('plugins-back');
const pluginListKey = ValueKey('plugin-list');
const pluginListLoadingKey = ValueKey('plugin-list-loading');
const pluginListErrorKey = ValueKey('plugin-list-error');
const pluginListRetryKey = ValueKey('plugin-list-retry');
const pluginListEmptyKey = ValueKey('plugin-list-empty');
const pluginAddKey = ValueKey('plugin-add');
const pluginRestoreKey = ValueKey('plugin-restore-built-ins');
const pluginMessageKey = ValueKey('plugin-message');

/// The widest the list grows; wider windows leave margins.
const double _maxContentWidth = 720;

/// Smallest target on Android (the stricter of 44 pt and 48 dp).
const double _minTarget = 48;

/// The Settings tab section that leads to the Plugins screen.
class PluginsSettingsSection extends StatelessWidget {
  const PluginsSettingsSection({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 4),
          child: Semantics(
            header: true,
            child: Text('Plugins', style: theme.textTheme.titleMedium),
          ),
        ),
        Semantics(
          button: true,
          label: 'Plugins',
          container: true,
          excludeSemantics: true,
          onTap: () => unawaited(context.push(pluginsLocation)),
          child: InkWell(
            key: pluginsRowKey,
            onTap: () => unawaited(context.push(pluginsLocation)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: _minTarget),
              child: const Row(
                children: [
                  Expanded(child: Text('Plugins')),
                  Icon(Icons.chevron_right),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Settings > Plugins: every installed plugin with its status and switch,
/// and the "Add plugin" action.
class PluginListScreen extends ConsumerWidget {
  const PluginListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plugins = ref.watch(installedPluginsProvider);
    // The host's scheduled update check, once, when this screen opens.
    ref.watch(pluginUpdateCheckOnOpenProvider);
    return PlaceholderScreen(
      title: 'Plugins',
      leading: IconButton(
        key: pluginsBackKey,
        tooltip: 'Back',
        icon: const Icon(Icons.arrow_back),
        onPressed: () => _back(context),
      ),
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: _maxContentWidth),
              child: _body(context, ref, plugins),
            ),
          ),
        ),
      ],
    );
  }

  Widget _body(
    BuildContext context,
    WidgetRef ref,
    AsyncValue<List<InstalledPluginView>> plugins,
  ) {
    // A failed re-read keeps showing the last good list.
    final list = plugins.value;
    if (list != null) {
      return list.isEmpty ? const _EmptyPlugins() : _Loaded(plugins: list);
    }
    if (plugins.hasError) {
      return _LoadError(
        error: plugins.error!,
        onRetry: () => ref.invalidate(installedPluginsProvider),
      );
    }
    return const _Loading();
  }

  void _back(BuildContext context) {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.settings);
    }
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Semantics(
        label: 'Loading plugins',
        child: const CircularProgressIndicator(key: pluginListLoadingKey),
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final unavailable = pluginHostUnavailableReason(error);
    final title = unavailable != null
        ? pluginsCouldNotStartTitle
        : "Couldn't load plugins";
    final message = unavailable ?? 'Something went wrong reading your plugins.';
    return SingleChildScrollView(
      key: pluginListErrorKey,
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: GolpoSpacing.huge),
        child: Column(
          children: [
            ExcludeSemantics(
              child: Icon(
                Icons.extension_off_outlined,
                size: 48,
                color: palette.muted,
              ),
            ),
            const SizedBox(height: GolpoSpacing.xxxl),
            Semantics(
              header: true,
              child: Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: GolpoSpacing.md),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted),
            ),
            if (unavailable != null) ...[
              const SizedBox(height: GolpoSpacing.md),
              Text(
                pluginsCouldNotStartHint,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: palette.muted,
                ),
              ),
            ] else ...[
              const SizedBox(height: GolpoSpacing.xxl),
              FilledButton(
                key: pluginListRetryKey,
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

void _showMessage(ScaffoldMessengerState? messenger, String text) {
  if (text.isEmpty || messenger == null) return;
  messenger
    ..removeCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        key: pluginMessageKey,
        content: Text(text),
        duration: const Duration(seconds: 8),
        showCloseIcon: true,
      ),
    );
}

class _Loaded extends ConsumerWidget {
  const _Loaded({required this.plugins});

  final List<InstalledPluginView> plugins;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final busy = ref.watch(pluginActionsProvider);
    final updates =
        ref.watch(pluginUpdatesProvider).value ??
        const <String, PluginUpdateInfo>{};
    // Newest first, so the first alert of a plugin is the one to show.
    final alerts = <String, CreditAlertView>{};
    for (final a
        in ref.watch(creditAlertsProvider).value ?? const <CreditAlertView>[]) {
      alerts.putIfAbsent(a.pluginId, () => a);
    }
    return CoveredListView(
      key: pluginListKey,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: GolpoSpacing.xl),
          child: Text(
            'Plugins add places to search and sources for audiobooks and '
            'texts. Each one runs sandboxed with only the access listed on '
            'its page.',
            style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: GolpoSpacing.md),
          child: Semantics(
            header: true,
            child: Text('Installed', style: theme.textTheme.titleMedium),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(GolpoSpacing.xxl),
          ),
          child: Column(
            children: [
              for (final (i, p) in plugins.indexed) ...[
                if (i > 0) Divider(height: 1, color: palette.divider),
                PluginRow(
                  plugin: p,
                  alert: alerts[p.pluginId],
                  updateAvailable:
                      updates[p.pluginId]?.updateAvailable ?? false,
                  busy: busy.contains(p.pluginId),
                  showProgressSync: ref.watch(progressSyncShownProvider),
                  onOpen: () =>
                      unawaited(context.push(pluginDetailLocation(p.pluginId))),
                  onToggle: (on) => unawaited(_toggle(context, ref, p, on)),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: GolpoSpacing.xxl),
        const _AddPluginButton(),
        const SizedBox(height: GolpoSpacing.xxl),
      ],
    );
  }

  Future<void> _toggle(
    BuildContext context,
    WidgetRef ref,
    InstalledPluginView p,
    bool on,
  ) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final actions = ref.read(pluginActionsProvider.notifier);
    if (ref.read(pluginActionsProvider).contains(p.pluginId)) return;
    final outcome = await (on
        ? actions.enable(p.pluginId)
        : actions.disable(p.pluginId));
    _showMessage(messenger, toggleOutcomeMessage(p.name, outcome));
  }
}

class _AddPluginButton extends StatelessWidget {
  const _AddPluginButton();

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      key: pluginAddKey,
      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
      onPressed: () => unawaited(context.push(addPluginLocation)),
      icon: const Icon(Icons.add),
      label: const Text('Add plugin'),
    );
  }
}

class _EmptyPlugins extends ConsumerStatefulWidget {
  const _EmptyPlugins();

  @override
  ConsumerState<_EmptyPlugins> createState() => _EmptyPluginsState();
}

class _EmptyPluginsState extends ConsumerState<_EmptyPlugins> {
  var _restoring = false;

  Future<void> _restore() async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _restoring = true);
    final outcome = await ref
        .read(pluginActionsProvider.notifier)
        .restoreBuiltIns();
    if (mounted) setState(() => _restoring = false);
    _showMessage(messenger, restoreOutcomeMessage(outcome));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    const minimum = Size(_minTarget, _minTarget);
    final offered = ref.watch(bundledPluginsOfferedProvider)
        ? ref.watch(builtInPluginsProvider).value ?? const []
        : null;
    return SingleChildScrollView(
      key: pluginListEmptyKey,
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: GolpoSpacing.huge),
        child: Column(
          children: [
            ExcludeSemantics(
              child: Icon(
                Icons.extension_outlined,
                size: 48,
                color: palette.muted,
              ),
            ),
            const SizedBox(height: GolpoSpacing.xxxl),
            Semantics(
              header: true,
              child: Text(
                'No plugins installed',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: GolpoSpacing.md),
            Text(
              'Add a plugin to search and get audiobooks and texts from more '
              'places.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted),
            ),
            const SizedBox(height: GolpoSpacing.xxl),
            // The plugins of Golpo first, where the app only offers them; a
            // list that cannot be read is left out, "Add plugin" says why.
            if (offered != null && offered.isNotEmpty) ...[
              OfferedPlugins(entries: offered),
              const SizedBox(height: GolpoSpacing.xxl),
            ],
            FilledButton(
              key: pluginAddKey,
              style: FilledButton.styleFrom(minimumSize: minimum),
              onPressed: () => unawaited(context.push(addPluginLocation)),
              child: const Text('Add plugin'),
            ),
            if (offered == null) ...[
              const SizedBox(height: GolpoSpacing.lg),
              OutlinedButton(
                key: pluginRestoreKey,
                style: OutlinedButton.styleFrom(minimumSize: minimum),
                onPressed: _restoring ? null : () => unawaited(_restore()),
                child: const Text('Restore built-in plugins'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
