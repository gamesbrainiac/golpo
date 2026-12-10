import 'dart:async';

import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the confirmation sheet's content.
const spendSheetKey = ValueKey('spend-confirmation-sheet');

/// Key of the sheet's confirm ("Use 1 credit") button.
const spendConfirmKey = ValueKey('spend-confirm');

/// Key of the sheet's Cancel button (focused when the sheet opens).
const spendCancelKey = ValueKey('spend-cancel');

/// Key of the summary the screen reader reads as one node.
const spendSummaryKey = ValueKey('spend-summary');

/// How long the confirm button stays disabled after the sheet appears: a tap
/// meant for whatever was under the finger as the sheet slid in (a double
/// tap on "Get", a tap-jacking overlay timed to the animation) cannot spend.
/// The spec sets no number; 600 ms covers the sheet's entrance animation and
/// is shorter than anyone reads the cost.
const Duration spendConfirmArmDelay = Duration(milliseconds: 600);

/// Smallest touch target of the sheet's buttons (spec: 44 pt; the app's
/// Android minimum is 48 dp, so 48 covers both).
const double _minTarget = 48;

/// "1 credit", "3 credits".
String creditsText(int n) => n == 1 ? '1 credit' : '$n credits';

/// The sentence the sheet asks and the screen reader announces:
/// "Use 1 credit for Dracula from Mock Store?".
String spendQuestion({
  required int credits,
  required String title,
  required String pluginName,
}) => 'Use ${creditsText(credits)} for $title from $pluginName?';

/// The host-owned confirmation shown before every credit spend (spec,
/// "Host-confirmed acquisition"; design D8). It only reports the user's
/// choice: [onConfirm] runs once, from the confirm button, after
/// [armDelay]; every other way out (Cancel, barrier tap, back, swipe down,
/// the app going to the background) closes it without running [onConfirm].
///
/// Everything shown comes from the host: the title and cost from the
/// validated `getDetails` result ([offer]), the plugin's name and trust
/// label from its installed manifest. Plugin-supplied text is plain text,
/// cut to a few lines, and always attributed ("from Mock Store").
class SpendConfirmationSheet extends StatefulWidget {
  const SpendConfirmationSheet({
    super.key,
    required this.offer,
    required this.pluginName,
    required this.onConfirm,
    this.trustLabel,
    this.creditBalance,
    this.armDelay = spendConfirmArmDelay,
  });

  final SpendOffer offer;

  /// The plugin's display name from its manifest.
  final String pluginName;

  /// The plugin's trust level as shown elsewhere ("First-party",
  /// "Unverified"), when known.
  final String? trustLabel;

  /// The account's last known credit balance, when known.
  final int? creditBalance;

  final Duration armDelay;

  /// Called at most once, from the confirm button.
  final VoidCallback onConfirm;

  @override
  State<SpendConfirmationSheet> createState() => _SpendConfirmationSheetState();
}

class _SpendConfirmationSheetState extends State<SpendConfirmationSheet>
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Focus starts on Cancel; this makes sure the cost is heard first.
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

  void _close() {
    if (_closing) return;
    _closing = true;
    _arm?.cancel();
    Navigator.of(context).pop();
  }

  void _confirm() {
    if (_closing || !_armed) return;
    _closing = true;
    widget.onConfirm();
    Navigator.of(context).pop();
  }

  String get _summary {
    final offer = widget.offer;
    final parts = <String>[
      spendQuestion(
        credits: offer.credits,
        title: offer.title,
        pluginName: widget.pluginName,
      ),
      if (widget.trustLabel case final trust?) 'Plugin: $trust.',
      if (widget.creditBalance case final balance?)
        'Your balance: ${creditsText(balance)}.',
    ];
    return parts.join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final offer = widget.offer;
    final cost = creditsText(offer.credits);
    final balance = widget.creditBalance;
    final muted = theme.textTheme.bodyMedium?.copyWith(color: palette.muted);

    Widget line(String label, String value, {Color? color}) => Padding(
      padding: const EdgeInsets.only(top: GolpoSpacing.md),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: GolpoSpacing.lg,
        children: [
          Text(label, style: muted),
          Text(
            value,
            style: theme.textTheme.titleMedium?.copyWith(color: color),
          ),
        ],
      ),
    );

    return Column(
      key: spendSheetKey,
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
                Semantics(
                  header: true,
                  child: Text('Use $cost?', style: theme.textTheme.titleLarge),
                ),
                const SizedBox(height: GolpoSpacing.md),
                Semantics(
                  key: spendSummaryKey,
                  container: true,
                  label: _summary,
                  excludeSemantics: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        offer.title,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: GolpoSpacing.xs),
                      Text(
                        [
                          'From ${widget.pluginName}',
                          ?widget.trustLabel,
                        ].join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: muted,
                      ),
                      line('Cost', cost, color: palette.accent),
                      if (balance != null) ...[
                        line('Your balance', creditsText(balance)),
                        if (balance >= offer.credits)
                          line(
                            'After this',
                            creditsText(balance - offer.credits),
                          )
                        else
                          Padding(
                            padding: const EdgeInsets.only(
                              top: GolpoSpacing.md,
                            ),
                            child: Text(
                              'This is more than your balance; the store may '
                              'refuse it.',
                              style: muted?.copyWith(color: palette.danger),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: GolpoSpacing.lg),
                Text(
                  'Golpo asks every time a plugin wants to spend credits.',
                  style: muted,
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
                  key: spendCancelKey,
                  autofocus: true,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(_minTarget, _minTarget),
                  ),
                  onPressed: _close,
                  child: Text(
                    'Cancel',
                    textAlign: TextAlign.center,
                    semanticsLabel: 'Cancel, do not use $cost',
                  ),
                ),
              ),
              const SizedBox(width: GolpoSpacing.lg),
              Expanded(
                child: FilledButton(
                  key: spendConfirmKey,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(_minTarget, _minTarget),
                  ),
                  onPressed: _armed && !_closing ? _confirm : null,
                  child: Text(
                    'Use $cost',
                    textAlign: TextAlign.center,
                    semanticsLabel: 'Use $cost for ${offer.title}',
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
