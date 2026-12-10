import 'dart:async';

import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_navigation.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_web_view.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the sheet's content.
const signInSheetKey = ValueKey('sign-in-sheet');

/// Key of the close ("Cancel sign-in") button.
const signInCloseKey = ValueKey('sign-in-close');

/// Key of the back button (the page's history).
const signInBackKey = ValueKey('sign-in-back');

/// Key of the host-drawn domain bar.
const signInDomainBarKey = ValueKey('sign-in-domain-bar');

/// Key of "Try again" in the load error state.
const signInRetryKey = ValueKey('sign-in-retry');

/// Smallest touch target (spec: 44 pt; the app's Android minimum is 48 dp,
/// so 48 covers both).
const double _minTarget = 48;

/// The sheet's title and its first announcement: "Sign in to Mock Store".
String signInTitle(String pluginName) => 'Sign in to $pluginName';

/// How the sheet ended, for its controller.
sealed class SignInSheetFinish {
  const SignInSheetFinish();
}

/// The page reached the plugin's callback address.
final class SignInSheetReachedCallback extends SignInSheetFinish {
  const SignInSheetReachedCallback(this.url);

  final String url;
}

/// The user closed the sheet, or the host asked it to close.
final class SignInSheetClosed extends SignInSheetFinish {
  const SignInSheetClosed();
}

/// The host-owned sign-in sheet of the isolated web view (design D7; spec
/// "Host-mediated sign-in flow", "Navigation leaves the sign-in domains",
/// "Sign-in sheet is accessible").
///
/// The page runs in [webViewHost]'s web view with no script channel. Above
/// it, outside the web content (so the page cannot draw over it or imitate
/// it), sits a header with the plugin's name and the close button, and a
/// non-scrolling domain bar that shows the current page's registrable
/// domain, its host, the lock state and whether it is one of the plugin's
/// sign-in domains; it follows every navigation, redirect and history
/// change, and a screen reader hears each change of domain.
///
/// Every navigation is decided by [policy] before it is sent; the callback
/// address ends the sheet with [SignInSheetReachedCallback] (it is never
/// loaded). Closing (close button, back with no page history, [close]) ends
/// it with [SignInSheetClosed]. Either way the sheet pops itself after
/// calling [onFinish] once.
class SignInSheet extends StatefulWidget {
  const SignInSheet({
    super.key,
    required this.request,
    required this.webViewHost,
    required this.onFinish,
    this.policy = SignInNavigationPolicy.strict,
    this.close,
  });

  final SignInSheetRequest request;
  final SignInWebViewHost webViewHost;
  final SignInNavigationPolicy policy;

  /// Called at most once, just before the sheet pops.
  final void Function(SignInSheetFinish finish) onFinish;

  /// Completes when the host wants the sheet closed (the call ended).
  final Future<void>? close;

  @override
  State<SignInSheet> createState() => _SignInSheetState();
}

class _SignInSheetState extends State<SignInSheet> {
  late final SignInWebView _view;
  SignInDomainBarState _bar = const SignInDomainBarState.unknown();
  bool _loading = true;
  bool _failed = false;
  bool _canGoBack = false;
  bool _finished = false;

  SignInSheetRequest get _request => widget.request;

  @override
  void initState() {
    super.initState();
    _view = widget.webViewHost.create(
      SignInWebViewEvents(
        onNavigationRequest: _onNavigationRequest,
        onUrlChanged: _onUrlChanged,
        onLoading: _onLoading,
        onLoadFailed: _onLoadFailed,
      ),
    );
    unawaited(widget.close?.then((_) => _finish(const SignInSheetClosed())));
    unawaited(_view.load(_request.startUrl));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      announceToScreenReader(context, signInTitle(_request.pluginName));
    });
  }

  @override
  void dispose() {
    _view.dispose();
    super.dispose();
  }

  bool _onNavigationRequest(String url, {required bool isMainFrame}) {
    if (_finished) return false;
    final decision = widget.policy.decide(
      _request,
      url,
      isMainFrame: isMainFrame,
    );
    switch (decision) {
      case SignInNavigationAllow():
        return true;
      case SignInNavigationRefuse():
        return false;
      case SignInNavigationComplete(:final callbackUrl):
        _finish(SignInSheetReachedCallback(callbackUrl));
        return false;
    }
  }

  void _onUrlChanged(String url) {
    if (!mounted || _finished) return;
    // Only a URL the sheet would load can be the page's: Android reports a
    // refused redirect's URL (a custom scheme) as the new URL although
    // nothing was loaded; the bar keeps showing the page that is there.
    final allowed = widget.policy.decide(_request, url, isMainFrame: true);
    if (allowed is! SignInNavigationAllow) return;
    final next = widget.policy.domainBar(_request, url);
    final before = _bar;
    if (next != before) {
      setState(() => _bar = next);
      final domain = next.domain;
      if (domain != null && domain != before.domain) {
        announceToScreenReader(context, _domainSentence(next));
      }
    }
    unawaited(_refreshBack());
  }

  void _onLoading(bool loading) {
    if (!mounted || _finished) return;
    setState(() {
      _loading = loading;
      if (loading) _failed = false;
    });
    if (!loading) unawaited(_refreshBack());
  }

  void _onLoadFailed() {
    if (!mounted || _finished) return;
    setState(() {
      _failed = true;
      _loading = false;
    });
    announceToScreenReader(context, 'The page could not be loaded.');
  }

  Future<void> _refreshBack() async {
    final can = await _view.canGoBack();
    if (mounted && can != _canGoBack) setState(() => _canGoBack = can);
  }

  void _finish(SignInSheetFinish finish) {
    if (_finished || !mounted) return;
    _finished = true;
    widget.onFinish(finish);
    // Remove this sheet's own route, even if something was pushed above it.
    final route = ModalRoute.of(context);
    final navigator = Navigator.of(context);
    if (route == null || route.isCurrent) {
      navigator.pop();
    } else {
      navigator.removeRoute(route);
    }
  }

  Future<void> _back() async {
    if (_finished) return;
    if (await _view.canGoBack()) {
      await _view.goBack();
    } else {
      _finish(const SignInSheetClosed());
    }
  }

  void _retry() {
    setState(() {
      _failed = false;
      _loading = true;
    });
    unawaited(_retryLoad());
  }

  Future<void> _retryLoad() async {
    final current = await _view.currentUrl();
    if (current == null || current.isEmpty || current == 'about:blank') {
      await _view.load(_request.startUrl);
    } else {
      await _view.reload();
    }
  }

  String _domainSentence(SignInDomainBarState bar) {
    final parts = <String>[
      'Page domain ${bar.domain}',
      if (bar.host != null && bar.host != bar.domain) 'site ${bar.host}',
      bar.secure ? 'secure connection' : 'not secure',
      if (!bar.onSignInDomain) 'not a sign-in domain of ${_request.pluginName}',
    ];
    return '${parts.join(', ')}.';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final title = signInTitle(_request.pluginName);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_back());
      },
      child: Material(
        key: signInSheetKey,
        color: palette.surface,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                GolpoSpacing.xs,
                GolpoSpacing.xs,
                GolpoSpacing.xs,
                0,
              ),
              child: Row(
                children: [
                  IconButton(
                    key: signInCloseKey,
                    constraints: const BoxConstraints(
                      minWidth: _minTarget,
                      minHeight: _minTarget,
                    ),
                    onPressed: () => _finish(const SignInSheetClosed()),
                    icon: const Icon(
                      Icons.close,
                      semanticLabel: 'Cancel sign-in',
                    ),
                  ),
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        title,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                  ),
                  IconButton(
                    key: signInBackKey,
                    constraints: const BoxConstraints(
                      minWidth: _minTarget,
                      minHeight: _minTarget,
                    ),
                    onPressed: _canGoBack ? () => unawaited(_back()) : null,
                    icon: const Icon(
                      Icons.arrow_back,
                      semanticLabel: 'Previous page',
                    ),
                  ),
                ],
              ),
            ),
            _DomainBar(
              bar: _bar,
              pluginName: _request.pluginName,
              sentence: _bar.domain == null ? null : _domainSentence(_bar),
            ),
            SizedBox(
              height: 3,
              child: _loading
                  ? LinearProgressIndicator(
                      semanticsLabel: 'Loading the sign-in page',
                      color: palette.accent,
                      backgroundColor: palette.divider,
                    )
                  : null,
            ),
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ExcludeSemantics(
                    excluding: _failed,
                    child: _view.build(context),
                  ),
                  if (_failed)
                    _LoadError(
                      onRetry: _retry,
                      onCancel: () => _finish(const SignInSheetClosed()),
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

class _DomainBar extends StatelessWidget {
  const _DomainBar({
    required this.bar,
    required this.pluginName,
    required this.sentence,
  });

  final SignInDomainBarState bar;
  final String pluginName;
  final String? sentence;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final domain = bar.domain;
    final host = bar.host;
    final muted = theme.textTheme.bodySmall?.copyWith(color: palette.muted);
    return Semantics(
      key: signInDomainBarKey,
      container: true,
      liveRegion: true,
      label: sentence ?? 'Loading the sign-in page',
      excludeSemantics: true,
      child: Container(
        margin: const EdgeInsets.fromLTRB(
          GolpoSpacing.screenPadding,
          GolpoSpacing.xs,
          GolpoSpacing.screenPadding,
          GolpoSpacing.md,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: GolpoSpacing.lg,
          vertical: GolpoSpacing.md,
        ),
        decoration: BoxDecoration(
          color: palette.raised,
          border: Border.all(color: palette.outline),
          borderRadius: BorderRadius.circular(GolpoSpacing.md),
        ),
        child: Row(
          children: [
            Icon(
              bar.secure ? Icons.lock : Icons.lock_open,
              size: 18,
              color: bar.secure ? palette.positive : palette.danger,
            ),
            const SizedBox(width: GolpoSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    domain ?? 'Loading…',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (host != null && host != domain)
                    Text(
                      host,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: muted,
                    ),
                  if (domain != null && !bar.onSignInDomain)
                    Text(
                      'Not a sign-in site of $pluginName',
                      style: muted?.copyWith(color: palette.danger),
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

class _LoadError extends StatelessWidget {
  const _LoadError({required this.onRetry, required this.onCancel});

  final VoidCallback onRetry;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    return ColoredBox(
      color: palette.surface,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(GolpoSpacing.screenPadding),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'The page could not be loaded.',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: GolpoSpacing.md),
              Text(
                'Check your connection and try again. Golpo never opens a '
                'page whose security certificate is not valid.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: palette.muted,
                ),
              ),
              const SizedBox(height: GolpoSpacing.lg),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: GolpoSpacing.lg,
                runSpacing: GolpoSpacing.md,
                children: [
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(_minTarget, _minTarget),
                    ),
                    onPressed: onCancel,
                    child: const Text('Cancel sign-in'),
                  ),
                  FilledButton(
                    key: signInRetryKey,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(_minTarget, _minTarget),
                    ),
                    onPressed: onRetry,
                    child: const Text('Try again'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
