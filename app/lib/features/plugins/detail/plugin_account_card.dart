import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_text.dart';
import 'package:golpo/features/plugins/detail/plugin_sign_out_dialog.dart';
import 'package:golpo/features/plugins/host/host_plugin_port.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo/features/plugins/providers/plugin_providers.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

/// Keys of the account card's parts, for tests.
const accountCardKey = ValueKey('plugin-account-card');
const accountLoadingKey = ValueKey('plugin-account-loading');
const accountErrorKey = ValueKey('plugin-account-error');
const accountNameKey = ValueKey('plugin-account-name');
const accountStateKey = ValueKey('plugin-account-state');
const accountCreditsKey = ValueKey('plugin-account-credits');
const accountOwnedKey = ValueKey('plugin-account-owned');
const accountUpdatedKey = ValueKey('plugin-account-updated');
const accountFailureKey = ValueKey('plugin-account-failure');
const accountRefreshKey = ValueKey('plugin-account-refresh');
const accountRetryKey = ValueKey('plugin-account-retry');
const accountRefreshingKey = ValueKey('plugin-account-refreshing');
const accountSignInKey = ValueKey('plugin-account-sign-in');
const accountSignOutKey = ValueKey('plugin-account-sign-out');

const double _minTarget = 48;

/// The current time, as the detail screen reads it (overridden in tests).
final pluginDetailNowProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// The seam for signing in and out of a plugin account: the account card and
/// the Search tab's sign-in action both go through it.
///
/// The default is [HostAccountLauncher], which runs the host's account
/// orchestration (`PluginAccountService`); a test overrides it.
abstract interface class PluginAccountLauncher {
  Future<void> signIn(String pluginId);
  Future<void> signOut(String pluginId);
}

/// The launcher over the started plugin host. Does nothing while the host is
/// not running (the callers read the account afterwards and see no change).
final class HostAccountLauncher implements PluginAccountLauncher {
  HostAccountLauncher(this._ref);

  final Ref _ref;

  Future<PluginAccountService?> _accounts() async {
    final handle = await _ref.read(pluginHostProvider.future);
    return handle is PluginHostReady ? handle.host.accounts : null;
  }

  @override
  Future<void> signIn(String pluginId) async {
    await (await _accounts())?.signIn(pluginId);
  }

  @override
  Future<void> signOut(String pluginId) async {
    await (await _accounts())?.signOut(pluginId);
  }
}

/// The handler of the Sign in and Sign out buttons; null shows the
/// "not available" message (tests).
final pluginAccountLauncherProvider = Provider<PluginAccountLauncher?>(
  HostAccountLauncher.new,
);

/// The account card of a plugin with the `account` capability: sign-in state,
/// display name, credits, owned count, and how old those values are. After a
/// failed refresh (offline, signed out, rate limited) the last-known values
/// stay on screen with their age and a way to try again.
class PluginAccountCard extends ConsumerStatefulWidget {
  const PluginAccountCard({
    super.key,
    required this.pluginId,
    required this.pluginName,
    required this.onMessage,
  });

  final String pluginId;

  /// Named in the sign-out confirmation.
  final String pluginName;

  /// Shows a short message to the user.
  final void Function(String text) onMessage;

  @override
  ConsumerState<PluginAccountCard> createState() => _PluginAccountCardState();
}

class _PluginAccountCardState extends ConsumerState<PluginAccountCard> {
  Timer? _tick;
  bool _askingSignOut = false;

  @override
  void initState() {
    super.initState();
    // The age ("5 minutes ago") moves on while the screen is open.
    _tick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    await ref.read(pluginAccountProvider(widget.pluginId).notifier).refresh();
  }

  Future<void> _launch(
    Future<void> Function(PluginAccountLauncher l) action,
  ) async {
    final launcher = ref.read(pluginAccountLauncherProvider);
    if (launcher == null) {
      widget.onMessage(accountSeamMessage);
      return;
    }
    await action(launcher);
  }

  /// Sign out only after the user confirms. A second tap while the question is
  /// already open does nothing, so the sign-out runs once.
  Future<void> _confirmSignOut() async {
    if (_askingSignOut) return;
    _askingSignOut = true;
    try {
      final confirmed = await confirmPluginSignOut(
        context,
        name: widget.pluginName,
      );
      if (confirmed && mounted) {
        await _launch((l) => l.signOut(widget.pluginId));
      }
    } finally {
      _askingSignOut = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final account = ref.watch(pluginAccountProvider(widget.pluginId));
    final Widget body;
    final view = account.value;
    if (view != null) {
      body = _Loaded(
        view: view,
        now: ref.watch(pluginDetailNowProvider)(),
        onRefresh: () => unawaited(_refresh()),
        onSignIn: () => unawaited(_launch((l) => l.signIn(widget.pluginId))),
        onSignOut: () => unawaited(_confirmSignOut()),
      );
    } else if (account.hasError) {
      body = _ReadFailed(
        unavailable: pluginHostUnavailableReason(account.error!) != null,
        onRetry: () => ref.invalidate(pluginAccountProvider(widget.pluginId)),
      );
    } else {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(GolpoSpacing.lg),
          child: Semantics(
            label: 'Loading account',
            child: const CircularProgressIndicator(key: accountLoadingKey),
          ),
        ),
      );
    }
    return DecoratedBox(
      key: accountCardKey,
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(GolpoSpacing.xxl),
      ),
      child: Padding(
        padding: const EdgeInsets.all(GolpoSpacing.xl),
        child: body,
      ),
    );
  }
}

class _ReadFailed extends StatelessWidget {
  const _ReadFailed({required this.unavailable, required this.onRetry});

  final bool unavailable;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      key: accountErrorKey,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          unavailable ? accountsUnavailableText : "Couldn't read the account.",
          style: theme.textTheme.bodyLarge,
        ),
        if (!unavailable) ...[
          const SizedBox(height: GolpoSpacing.md),
          OutlinedButton(
            key: accountRetryKey,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(_minTarget, _minTarget),
            ),
            onPressed: onRetry,
            child: const Text(retryLabel),
          ),
        ],
      ],
    );
  }
}

class _Loaded extends StatelessWidget {
  const _Loaded({
    required this.view,
    required this.now,
    required this.onRefresh,
    required this.onSignIn,
    required this.onSignOut,
  });

  final AccountView view;
  final DateTime now;
  final VoidCallback onRefresh;
  final VoidCallback onSignIn;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final v = view;
    final signedIn = v.signIn == AccountSignIn.signedIn;
    final failure = v.lastRefreshFailure;
    final name = v.displayName;
    final updated = v.updatedAt;
    // Values are shown whenever the plugin reported them, also when the
    // state is "expired" or a refresh failed: they are the last known ones.
    final hasValues =
        name != null || v.creditBalance != null || v.ownedCount != null;
    final age = updated == null ? null : lastUpdatedText(updated, now);
    final spoken = [
      if (name != null && signedIn)
        'Signed in as $name'
      else
        signInStateText(v.signIn),
      if (v.creditBalance != null) 'Credits ${v.creditBalance}',
      if (v.ownedCount != null) 'Owned books ${v.ownedCount}',
      if (hasValues && age != null) age,
    ].join('. ');
    final canSignIn =
        v.signIn == AccountSignIn.signedOut ||
        v.signIn == AccountSignIn.authRequired ||
        v.signIn == AccountSignIn.unknown;
    final canRefresh = v.signIn != AccountSignIn.signedOut;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          container: true,
          label: spoken,
          excludeSemantics: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (name != null)
                Text(
                  name,
                  key: accountNameKey,
                  style: theme.textTheme.titleLarge,
                ),
              Text(
                signInStateText(v.signIn),
                key: accountStateKey,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: switch (v.signIn) {
                    AccountSignIn.signedIn => palette.positive,
                    AccountSignIn.authRequired => palette.accent,
                    _ => palette.muted,
                  },
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (v.creditBalance != null || v.ownedCount != null) ...[
                const SizedBox(height: GolpoSpacing.lg),
                Wrap(
                  spacing: GolpoSpacing.xxxl,
                  runSpacing: GolpoSpacing.md,
                  children: [
                    if (v.creditBalance != null)
                      _Stat(
                        key: accountCreditsKey,
                        value: '${v.creditBalance}',
                        label: 'Credits',
                      ),
                    if (v.ownedCount != null)
                      _Stat(
                        key: accountOwnedKey,
                        value: '${v.ownedCount}',
                        label: 'Owned books',
                      ),
                  ],
                ),
              ],
              if (age != null && (hasValues || signedIn)) ...[
                const SizedBox(height: GolpoSpacing.md),
                Text(
                  age,
                  key: accountUpdatedKey,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: palette.muted,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (failure != null) ...[
          const SizedBox(height: GolpoSpacing.md),
          Semantics(
            container: true,
            liveRegion: true,
            child: Column(
              key: accountFailureKey,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  refreshFailureText(failure),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: palette.accent,
                  ),
                ),
                if (failure.pluginMessage case final m? when m.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: GolpoSpacing.xs),
                    child: Text(
                      'The plugin said: $m',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: palette.muted,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: GolpoSpacing.lg),
        Wrap(
          spacing: GolpoSpacing.lg,
          runSpacing: GolpoSpacing.md,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (canSignIn)
              FilledButton(
                key: accountSignInKey,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(_minTarget, _minTarget),
                ),
                onPressed: onSignIn,
                child: Text(
                  v.signIn == AccountSignIn.authRequired
                      ? 'Sign in again'
                      : signInLabel,
                ),
              ),
            if (canRefresh)
              v.refreshing
                  ? Semantics(
                      container: true,
                      label: 'Refreshing account',
                      excludeSemantics: true,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minWidth: _minTarget,
                          minHeight: _minTarget,
                        ),
                        child: const Center(
                          child: SizedBox(
                            key: accountRefreshingKey,
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(strokeWidth: 2.5),
                          ),
                        ),
                      ),
                    )
                  : OutlinedButton(
                      key: failure != null
                          ? accountRetryKey
                          : accountRefreshKey,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(_minTarget, _minTarget),
                      ),
                      onPressed: onRefresh,
                      child: Text(failure != null ? retryLabel : refreshLabel),
                    ),
            if (signedIn)
              OutlinedButton(
                key: accountSignOutKey,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(_minTarget, _minTarget),
                ),
                onPressed: onSignOut,
                child: const Text(signOutLabel),
              ),
          ],
        ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({super.key, required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(value, style: theme.textTheme.headlineSmall),
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(color: palette.muted),
        ),
      ],
    );
  }
}
