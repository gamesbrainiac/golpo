import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/plugins/detail/plugin_access_section.dart';
import 'package:golpo/features/plugins/detail/plugin_account_card.dart';
import 'package:golpo/features/plugins/detail/plugin_acquisition_history.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_text.dart';
import 'package:golpo/features/plugins/detail/plugin_include_in_search.dart';
import 'package:golpo/features/plugins/detail/plugin_network_override.dart';
import 'package:golpo/features/plugins/detail/plugin_remove_dialog.dart';
import 'package:golpo/features/plugins/detail/plugin_report_section.dart';
import 'package:golpo/features/plugins/detail/plugin_settings_section.dart';
import 'package:golpo/features/plugins/detail/plugin_settings_text.dart';
import 'package:golpo/features/plugins/host/host_plugin_port.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/plugins/list/plugin_list_text.dart';
import 'package:golpo/features/plugins/list/plugin_row.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo/features/plugins/providers/plugin_providers.dart';
import 'package:golpo/features/plugins/update/link_update_providers.dart';
import 'package:golpo/features/plugins/update/link_update_text.dart';
import 'package:golpo/features/plugins/update/plugin_update_section.dart';
import 'package:golpo/shell/placeholder_screen.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo/widgets/covered_scroll.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// The route (below the detail screen) of the plugin's log.
const pluginLogRoutePath = 'log';
const pluginLogRouteName = 'pluginLog';

/// The location of the log screen of [pluginId].
String pluginLogLocation(String pluginId) =>
    '${pluginDetailLocation(pluginId)}/$pluginLogRoutePath';

/// Keys of the screen's parts, for tests.
const detailBackKey = ValueKey('plugin-detail-back');
const detailListKey = ValueKey('plugin-detail-list');
const detailLoadingKey = ValueKey('plugin-detail-loading');
const detailErrorKey = ValueKey('plugin-detail-error');
const detailRetryKey = ValueKey('plugin-detail-retry');
const detailUnknownKey = ValueKey('plugin-detail-unknown');
const detailUnknownBackKey = ValueKey('plugin-detail-unknown-back');
const detailNameKey = ValueKey('plugin-detail-name');
const detailIconKey = ValueKey('plugin-detail-icon');
const detailTrustKey = ValueKey('plugin-detail-trust');
const detailStatusKey = ValueKey('plugin-detail-status');
const detailToggleKey = ValueKey('plugin-detail-toggle');
const detailToggleBusyKey = ValueKey('plugin-detail-toggle-busy');
const detailVersionKey = ValueKey('plugin-detail-version');
const detailPublisherKey = ValueKey('plugin-detail-publisher');
const detailTrustTextKey = ValueKey('plugin-detail-trust-text');
const detailLogLinkKey = ValueKey('plugin-detail-log-link');
const detailRemoveKey = ValueKey('plugin-detail-remove');
const detailRemovingKey = ValueKey('plugin-detail-removing');
const detailRemoveFailedKey = ValueKey('plugin-detail-remove-failed');
const detailMetadataDisclosureKey = ValueKey('plugin-detail-metadata-line');
const detailMessageKey = ValueKey('plugin-detail-message');

/// Key of the acknowledge button of credit alert [id].
ValueKey<String> detailAlertAcknowledgeKey(int id) =>
    ValueKey('plugin-detail-alert-ack-$id');
ValueKey<String> detailAlertKey(int id) => ValueKey('plugin-detail-alert-$id');

const double _maxContentWidth = 720;
const double _minTarget = 48;

/// Settings > Plugins > one plugin: header with status and switch, account
/// card, credit alerts, what the plugin can access, version and publisher,
/// the log link and Remove.
///
/// The settings rows (6.5) sit between the credit alerts and the access
/// section. Seams left for later tasks: the log screen (6.9) replaces the
/// placeholder at [pluginLogLocation]; Sign in and Sign out are wired by
/// [pluginAccountLauncherProvider]; a "Resume" action for a paused plugin
/// has no spec or host action yet.
class PluginDetailScreen extends ConsumerStatefulWidget {
  const PluginDetailScreen({super.key, required this.pluginId});

  final String pluginId;

  @override
  ConsumerState<PluginDetailScreen> createState() => _PluginDetailScreenState();
}

class _PluginDetailScreenState extends ConsumerState<PluginDetailScreen> {
  var _removing = false;
  var _removeFailed = false;
  var _cancelledOnFail = 0;

  /// The last plugin shown, kept while a removal runs: the host drops the
  /// plugin before the outcome arrives and the screen must not flash empty.
  InstalledPluginView? _last;

  void _message(String text) {
    if (text.isEmpty) return;
    _showSnack(ScaffoldMessenger.maybeOf(context), text);
  }

  void _showSnack(ScaffoldMessengerState? messenger, String text) {
    if (text.isEmpty || messenger == null) return;
    messenger
      ..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: detailMessageKey,
          content: Text(text),
          duration: const Duration(seconds: 8),
          showCloseIcon: true,
        ),
      );
  }

  void _leave() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(pluginsLocation);
    }
  }

  Future<void> _toggle(InstalledPluginView p, bool on) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final actions = ref.read(pluginActionsProvider.notifier);
    if (ref.read(pluginActionsProvider).contains(p.pluginId)) return;
    final outcome = await (on
        ? actions.enable(p.pluginId)
        : actions.disable(p.pluginId));
    _showSnack(messenger, toggleOutcomeMessage(p.name, outcome));
  }

  Future<void> _remove(InstalledPluginView p) async {
    if (_removing) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final count = await ref
        .read(pluginActionsProvider.notifier)
        .inProgressDownloads(p.pluginId);
    if (!mounted) return;
    final detailBooks = await ref
        .read(pluginActionsProvider.notifier)
        .detailBooks(p.pluginId);
    if (!mounted) return;
    final answer = await confirmPluginRemoval(
      context,
      name: p.name,
      hasAccount: p.hasAccount,
      inProgressDownloads: count,
      detailBooks: detailBooks,
    );
    if (!answer.confirmed || !mounted || _removing) return;
    setState(() {
      _removing = true;
      _removeFailed = false;
    });
    final outcome = await ref
        .read(pluginActionsProvider.notifier)
        .remove(p.pluginId, removeDetails: answer.removeDetails);
    final text = removeOutcomeMessage(p.name, outcome);
    if (text == null) {
      // Still installed: stay and say why nothing happened.
      if (mounted) {
        setState(() {
          _removing = false;
          _removeFailed = true;
          _cancelledOnFail = outcome.cancelledDownloads;
        });
      }
      _showSnack(
        messenger,
        removeFailedText(p.name, cancelled: outcome.cancelledDownloads),
      );
      return;
    }
    _showSnack(messenger, text);
    if (!mounted) return;
    setState(() => _removing = false);
    _leave();
  }

  @override
  Widget build(BuildContext context) {
    final plugin = ref.watch(pluginStatusProvider(widget.pluginId));
    return PopScope(
      canPop: !_removing,
      child: Stack(
        children: [
          PlaceholderScreen(
            title: 'Plugin',
            leading: IconButton(
              key: detailBackKey,
              tooltip: 'Back',
              icon: const Icon(Icons.arrow_back),
              onPressed: _removing ? null : _leave,
            ),
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: _maxContentWidth,
                    ),
                    child: _body(plugin),
                  ),
                ),
              ),
            ],
          ),
          if (_removing) const _RemovingOverlay(),
        ],
      ),
    );
  }

  Widget _body(AsyncValue<InstalledPluginView?> plugin) {
    final view = plugin.value;
    if (view != null) {
      _last = view;
      return _Loaded(state: this, plugin: view);
    }
    if (_removing && _last != null) return _Loaded(state: this, plugin: _last!);
    if (plugin.hasValue) {
      return _Unknown(onBack: _leave);
    }
    if (plugin.hasError) {
      return _LoadError(
        error: plugin.error!,
        onRetry: () => ref.invalidate(installedPluginsProvider),
      );
    }
    return const Center(
      child: CircularProgressIndicator(key: detailLoadingKey),
    );
  }
}

class _RemovingOverlay extends StatelessWidget {
  const _RemovingOverlay();

  @override
  Widget build(BuildContext context) {
    final palette =
        Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark;
    return Positioned.fill(
      child: Semantics(
        container: true,
        liveRegion: true,
        label: removingLabel,
        child: ColoredBox(
          key: detailRemovingKey,
          color: palette.ground.withValues(alpha: 0.7),
          child: const Center(child: CircularProgressIndicator()),
        ),
      ),
    );
  }
}

class _Unknown extends StatelessWidget {
  const _Unknown({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    return CoveredScrollView.box(
      key: detailUnknownKey,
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
                unknownPluginTitle,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: GolpoSpacing.md),
            Text(
              unknownPluginBody,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted),
            ),
            const SizedBox(height: GolpoSpacing.xxl),
            FilledButton(
              key: detailUnknownBackKey,
              style: FilledButton.styleFrom(
                minimumSize: const Size(_minTarget, _minTarget),
              ),
              onPressed: onBack,
              child: const Text(backToPluginsLabel),
            ),
          ],
        ),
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
    return CoveredScrollView.box(
      key: detailErrorKey,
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
                unavailable != null
                    ? pluginsCouldNotStartTitle
                    : "Couldn't load this plugin",
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: GolpoSpacing.md),
            Text(
              unavailable ?? 'Something went wrong reading your plugins.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted),
            ),
            if (unavailable == null) ...[
              const SizedBox(height: GolpoSpacing.xxl),
              FilledButton(
                key: detailRetryKey,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(_minTarget, _minTarget),
                ),
                onPressed: onRetry,
                child: const Text(retryLabel),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Loaded extends ConsumerWidget {
  const _Loaded({required this.state, required this.plugin});

  final _PluginDetailScreenState state;
  final InstalledPluginView plugin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final p = plugin;
    final busy = ref.watch(pluginActionsProvider).contains(p.pluginId);
    final alerts =
        ref.watch(pluginCreditAlertsProvider(p.pluginId)).value ?? const [];

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(
        top: GolpoSpacing.xxl,
        bottom: GolpoSpacing.md,
      ),
      child: Semantics(
        header: true,
        child: Text(text, style: theme.textTheme.titleMedium),
      ),
    );

    return CoveredListView(
      key: detailListKey,
      children: [
        _Header(
          plugin: p,
          alert: alerts.firstOrNull,
          busy: busy,
          onToggle: (on) => unawaited(state._toggle(p, on)),
        ),
        if (p.hasAccount) ...[
          heading(accountHeading),
          PluginAccountCard(
            pluginId: p.pluginId,
            pluginName: p.name,
            onMessage: state._message,
          ),
        ],
        if (alerts.isNotEmpty) ...[
          heading(alertsHeading),
          for (final a in alerts) _Alert(alert: a),
        ],
        if (showsIncludeInSearch(p))
          Padding(
            padding: const EdgeInsets.only(top: GolpoSpacing.md),
            child: PluginIncludeInSearchRow(plugin: p),
          ),
        if (showsNetworkOverride(p))
          Padding(
            padding: const EdgeInsets.only(top: GolpoSpacing.md),
            child: PluginNetworkOverrideRow(plugin: p),
          ),
        if (p.settings.isNotEmpty || p.secretSettings.isNotEmpty) ...[
          heading(settingsHeading),
          PluginSettingsSection(plugin: p),
        ],
        heading(accessHeading),
        PluginAccessSection(plugin: p),
        if (p.capabilities.contains(PluginCapability.metadata))
          Padding(
            padding: const EdgeInsets.only(top: GolpoSpacing.md),
            child: Text(
              metadataDisclosureLine,
              key: detailMetadataDisclosureKey,
              style: theme.textTheme.bodyMedium,
            ),
          ),
        heading(aboutHeading),
        _About(plugin: p),
        if (ref.watch(pluginUpdateProvider(p.pluginId)) != null) ...[
          heading(updatesHeading),
          PluginUpdateSection(pluginId: p.pluginId, pluginName: p.name),
        ],
        PluginAcquisitionHistory(pluginId: p.pluginId),
        heading(activityHeading),
        _LogLink(plugin: p),
        heading(reportHeading),
        PluginReportSection(name: p.name, version: p.version),
        const SizedBox(height: GolpoSpacing.xxl),
        if (state._removeFailed)
          Padding(
            padding: const EdgeInsets.only(bottom: GolpoSpacing.md),
            child: Semantics(
              liveRegion: true,
              child: Text(
                removeFailedText(p.name, cancelled: state._cancelledOnFail),
                key: detailRemoveFailedKey,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: palette.danger,
                ),
              ),
            ),
          ),
        _RemoveButton(plugin: p, onPressed: () => unawaited(state._remove(p))),
        const SizedBox(height: GolpoSpacing.huge),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.plugin,
    required this.busy,
    required this.onToggle,
    this.alert,
  });

  final InstalledPluginView plugin;
  final CreditAlertView? alert;
  final bool busy;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final p = plugin;
    final status = statusOf(p, alert: alert);
    final statusColor = switch (status.tone) {
      PluginStatusTone.good => palette.positive,
      PluginStatusTone.neutral => palette.muted,
      PluginStatusTone.attention => palette.accent,
      PluginStatusTone.problem => palette.danger,
    };
    final on = p.state is PluginUiEnabled;
    final usable = canToggle(p.state) && !busy;
    final Widget control = busy
        ? const Center(
            child: SizedBox(
              key: detailToggleBusyKey,
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
          )
        : Switch(
            key: detailToggleKey,
            value: on,
            onChanged: usable ? onToggle : null,
          );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(GolpoSpacing.xxl),
      ),
      child: Padding(
        padding: const EdgeInsets.all(GolpoSpacing.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PluginIcon(
                  key: detailIconKey,
                  name: p.name,
                  iconPath: p.iconPath,
                ),
                const SizedBox(width: GolpoSpacing.lg),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          p.name,
                          key: detailNameKey,
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                      const SizedBox(height: GolpoSpacing.xs),
                      Semantics(
                        container: true,
                        label: trustSpoken(p.trust),
                        excludeSemantics: true,
                        child: TrustBadge(key: detailTrustKey, trust: p.trust),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: GolpoSpacing.lg),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Semantics(
                    container: true,
                    label: 'Status: ${status.spoken}',
                    excludeSemantics: true,
                    child: Column(
                      key: detailStatusKey,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          status.label,
                          style: theme.textTheme.bodyMedium?.copyWith(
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
                  ),
                ),
                const SizedBox(width: GolpoSpacing.md),
                Semantics(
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
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Alert extends ConsumerWidget {
  const _Alert({required this.alert});

  final CreditAlertView alert;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    return Padding(
      padding: const EdgeInsets.only(bottom: GolpoSpacing.md),
      child: DecoratedBox(
        key: detailAlertKey(alert.id),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(GolpoSpacing.xxl),
          border: Border.all(color: palette.accent),
        ),
        child: Padding(
          padding: const EdgeInsets.all(GolpoSpacing.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                container: true,
                liveRegion: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(alert.message, style: theme.textTheme.bodyMedium),
                    const SizedBox(height: GolpoSpacing.xs),
                    Text(
                      alert.hint,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: palette.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: GolpoSpacing.md),
              OutlinedButton(
                key: detailAlertAcknowledgeKey(alert.id),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(_minTarget, _minTarget),
                ),
                onPressed: () => unawaited(
                  ref
                      .read(pluginActionsProvider.notifier)
                      .acknowledgeAlert(alert.id),
                ),
                child: const Text(acknowledgeLabel),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _About extends StatelessWidget {
  const _About({required this.plugin});

  final InstalledPluginView plugin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final p = plugin;
    final publisher = p.publisher;

    Widget row(String label, Widget value, {Key? key}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: GolpoSpacing.sm),
      child: Wrap(
        key: key,
        crossAxisAlignment: WrapCrossAlignment.start,
        spacing: GolpoSpacing.lg,
        children: [
          SizedBox(
            width: 96,
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted),
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 120, maxWidth: 480),
            child: value,
          ),
        ],
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(GolpoSpacing.xxl),
      ),
      child: Padding(
        padding: const EdgeInsets.all(GolpoSpacing.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            row(
              'Version',
              Text(
                p.version ?? 'Unknown',
                key: detailVersionKey,
                style: theme.textTheme.bodyMedium,
              ),
            ),
            row(
              'Publisher',
              Text(
                publisher == null || publisher.isEmpty ? 'Unknown' : publisher,
                key: detailPublisherKey,
                style: theme.textTheme.bodyMedium,
              ),
            ),
            row(
              'Trust',
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    trustBadgeLabel(p.trust),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    trustExplanation(p.trust),
                    key: detailTrustTextKey,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: palette.muted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LogLink extends StatelessWidget {
  const _LogLink({required this.plugin});

  final InstalledPluginView plugin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    void open() => unawaited(context.push(pluginLogLocation(plugin.pluginId)));
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(GolpoSpacing.xxl),
      ),
      child: Semantics(
        button: true,
        container: true,
        label: '$logLinkLabel. $logLinkHint',
        excludeSemantics: true,
        onTap: open,
        child: InkWell(
          key: detailLogLinkKey,
          onTap: open,
          borderRadius: BorderRadius.circular(GolpoSpacing.xxl),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _minTarget),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: GolpoSpacing.xl,
                vertical: GolpoSpacing.md,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(logLinkLabel, style: theme.textTheme.bodyLarge),
                        Text(
                          logLinkHint,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: palette.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RemoveButton extends StatelessWidget {
  const _RemoveButton({required this.plugin, required this.onPressed});

  final InstalledPluginView plugin;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette =
        Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark;
    return Semantics(
      button: true,
      container: true,
      label: removeSpoken(plugin.name),
      excludeSemantics: true,
      onTap: onPressed,
      child: OutlinedButton.icon(
        key: detailRemoveKey,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(52),
          foregroundColor: palette.danger,
          side: BorderSide(color: palette.danger),
        ),
        onPressed: onPressed,
        icon: const Icon(Icons.delete_outline),
        label: const Text(removeLabel),
      ),
    );
  }
}
