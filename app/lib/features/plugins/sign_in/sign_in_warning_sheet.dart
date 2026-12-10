import 'dart:async';

import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the warning's content.
const signInWarningKey = ValueKey('sign-in-warning');

/// Key of "Continue to sign in".
const signInWarningContinueKey = ValueKey('sign-in-warning-continue');

/// Key of Cancel (focused when the warning opens).
const signInWarningCancelKey = ValueKey('sign-in-warning-cancel');

/// Key of the summary the screen reader reads as one node.
const signInWarningSummaryKey = ValueKey('sign-in-warning-summary');

/// How long "Continue to sign in" stays disabled after the warning appears,
/// as on the spend confirmation (`spendConfirmArmDelay`): a tap meant for
/// whatever was under the finger as the sheet slid in, or a tap-jacking
/// overlay timed to the animation, cannot skip the warning.
const Duration signInWarningArmDelay = Duration(milliseconds: 600);

/// Smallest touch target (spec: 44 pt; the app's Android minimum is 48 dp,
/// so 48 covers both).
const double _minTarget = 48;

/// The label of the button that opens the sign-in page (spec wording).
const signInWarningContinueLabel = 'Continue to sign in';

/// The warning's heading.
const signInWarningTitle = 'Unverified plugin';

/// The domain the warning names for [request]: the registrable domain of
/// its start page ("example.org"), in A-label form so a look-alike Unicode
/// name shows as `xn--`.
String signInWarningDomain(SignInSheetRequest request) {
  final host = request.startUrl.host;
  return registrableDomain(host) ?? host;
}

/// The sentences the warning shows and the screen reader announces.
List<String> signInWarningSentences(SignInSheetRequest request) {
  final name = request.pluginName;
  final host = request.startUrl.host;
  final domain = signInWarningDomain(request);
  final site = host == domain ? domain : '$domain ($host)';
  return [
    'Golpo has not verified $name. Golpo cannot confirm who made this '
        'plugin or what it does with your account.',
    '$name will see the account you sign in to on $site.',
    'Continue only if you trust $name.',
  ];
}

/// The host-owned warning shown before every sign-in of an unverified
/// account plugin (plugin-host-api spec, "Unverified account plugins warn at
/// every sign-in"; design D7; task 4.21). It is drawn by the app from
/// host-checked values only: the plugin's name from its installed manifest
/// (bounded, invisible and direction-changing characters removed by the
/// host) and the host of the start page the host already checked against
/// the plugin's declared sign-in domains. Nothing of the plugin or of a web
/// page is shown, and it has no "do not show again".
///
/// It only reports the user's choice: [onContinue] runs at most once, from
/// "Continue to sign in", after [armDelay]; every other way out (Cancel,
/// back, a swipe, the barrier, the app going to the background, [close])
/// closes it without running [onContinue].
class SignInWarningSheet extends StatefulWidget {
  const SignInWarningSheet({
    super.key,
    required this.request,
    required this.onContinue,
    this.close,
    this.armDelay = signInWarningArmDelay,
  });

  final SignInSheetRequest request;

  /// Called at most once, from "Continue to sign in", just before the
  /// warning pops.
  final VoidCallback onContinue;

  /// Completes when the host wants the warning closed (the call ended).
  final Future<void>? close;

  final Duration armDelay;

  @override
  State<SignInWarningSheet> createState() => _SignInWarningSheetState();
}

class _SignInWarningSheetState extends State<SignInWarningSheet>
    with WidgetsBindingObserver {
  Timer? _arm;
  bool _armed = false;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.armDelay <= Duration.zero) {
      _armed = true;
    } else {
      _arm = Timer(widget.armDelay, () {
        if (mounted) setState(() => _armed = true);
      });
    }
    unawaited(widget.close?.then((_) => _close()));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Focus starts on Cancel; this makes sure the warning is heard first.
      announceToScreenReader(context, _summary);
    });
  }

  @override
  void dispose() {
    _arm?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _close();
      case AppLifecycleState.resumed:
      case AppLifecycleState.inactive:
        break;
    }
  }

  String get _summary =>
      '$signInWarningTitle. ${signInWarningSentences(widget.request).join(' ')}';

  void _pop() {
    // Remove this warning's own route, even if something was pushed above.
    final route = ModalRoute.of(context);
    final navigator = Navigator.of(context);
    if (route == null || route.isCurrent) {
      navigator.pop();
    } else {
      navigator.removeRoute(route);
    }
  }

  void _close() {
    if (_closing || !mounted) return;
    _closing = true;
    _arm?.cancel();
    _pop();
  }

  void _continue() {
    if (_closing || !_armed || !mounted) return;
    _closing = true;
    widget.onContinue();
    _pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final request = widget.request;
    final host = request.startUrl.host;
    final domain = signInWarningDomain(request);
    final sentences = signInWarningSentences(request);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: palette.muted);

    return Column(
      key: signInWarningKey,
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(
              horizontal: GolpoSpacing.screenPadding,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.warning_amber_rounded, color: palette.danger),
                    const SizedBox(width: GolpoSpacing.md),
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          signInWarningTitle,
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: GolpoSpacing.md),
                Semantics(
                  key: signInWarningSummaryKey,
                  container: true,
                  label: sentences.join(' '),
                  excludeSemantics: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(sentences[0], style: theme.textTheme.bodyLarge),
                      const SizedBox(height: GolpoSpacing.md),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: GolpoSpacing.lg,
                          vertical: GolpoSpacing.md,
                        ),
                        decoration: BoxDecoration(
                          color: palette.raised,
                          border: Border.all(color: palette.outline),
                          borderRadius: BorderRadius.circular(GolpoSpacing.md),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Sign-in page', style: muted),
                            Text(
                              domain,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (host != domain) Text(host, style: muted),
                          ],
                        ),
                      ),
                      const SizedBox(height: GolpoSpacing.md),
                      Text(sentences[1], style: theme.textTheme.bodyLarge),
                      const SizedBox(height: GolpoSpacing.md),
                      Text(sentences[2], style: muted),
                    ],
                  ),
                ),
                const SizedBox(height: GolpoSpacing.lg),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            GolpoSpacing.screenPadding,
            GolpoSpacing.md,
            GolpoSpacing.screenPadding,
            GolpoSpacing.screenPadding,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: OutlinedButton(
                  key: signInWarningCancelKey,
                  autofocus: true,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(_minTarget, _minTarget),
                  ),
                  onPressed: _close,
                  child: const Text(
                    'Cancel',
                    textAlign: TextAlign.center,
                    semanticsLabel: 'Cancel, do not sign in',
                  ),
                ),
              ),
              const SizedBox(width: GolpoSpacing.lg),
              Expanded(
                child: FilledButton(
                  key: signInWarningContinueKey,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(_minTarget, _minTarget),
                  ),
                  onPressed: _armed && !_closing ? _continue : null,
                  child: Text(
                    signInWarningContinueLabel,
                    textAlign: TextAlign.center,
                    semanticsLabel:
                        '$signInWarningContinueLabel to $domain with '
                        '${request.pluginName}',
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
