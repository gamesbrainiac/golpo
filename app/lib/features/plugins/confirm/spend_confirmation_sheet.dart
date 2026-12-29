import 'dart:async';

import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/features/plugins/list/plugin_list_text.dart';
import 'package:golpo/features/plugins/list/plugin_row.dart' show TrustBadge;
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the confirmation sheet's content.
const spendSheetKey = ValueKey('spend-confirmation-sheet');

/// Key of the sheet's Confirm button.
const spendConfirmKey = ValueKey('spend-confirm');

/// Key of the sheet's Cancel button (focused when the sheet opens).
const spendCancelKey = ValueKey('spend-cancel');

/// Key of the summary the screen reader reads as one node.
const spendSummaryKey = ValueKey('spend-summary');

/// How long the Confirm button stays disabled after the sheet appears: a tap
/// meant for whatever was under the finger as the sheet slid in (a double
/// tap on "Use 1 credit", a tap-jacking overlay timed to the animation)
/// cannot spend. The spec sets no number; 600 ms covers the sheet's entrance
/// animation and is shorter than anyone reads the cost.
const Duration spendConfirmArmDelay = Duration(milliseconds: 600);

/// Smallest touch target of the sheet's buttons (spec: 44 pt; the app's
/// Android minimum is 48 dp, so 48 covers both).
const double _minTarget = 48;

/// Shows the host's spend confirmation for [sheet] (built by the core
/// `AcquisitionController` from validated details and a refreshed account)
/// and completes with true only after a tap on Confirm; false for Cancel, a
/// barrier tap, back, a swipe down, the app going to the background, or the
/// controller leaving the confirming state ([states] stops being
/// `AcquisitionConfirming`).
///
/// This is the app's ONLY spend confirmation. It mints nothing: the caller
/// asks the controller's `confirm()` for the approval after a true.
Future<bool> showSpendConfirmationSheet(
  BuildContext context, {
  required ConfirmationSheet sheet,
  required PluginTrust trust,
  Stream<AcquisitionState>? states,
  Duration armDelay = spendConfirmArmDelay,
}) async {
  final confirmed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    // Its buttons stand above the system bar and the mini player.
    builder: (_) => SafeArea(
      top: false,
      child: SpendConfirmationSheet(
        sheet: sheet,
        trust: trust,
        states: states,
        armDelay: armDelay,
      ),
    ),
  );
  return confirmed ?? false;
}

/// The host-owned confirmation shown before every credit spend (spec,
/// "Host-owned confirmation before spending"; design D6). It only reports the
/// user's choice: it pops `true` once, from Confirm, after [armDelay]; every
/// other way out pops without it.
///
/// Everything shown comes from the core's [ConfirmationSheet]: the title,
/// the cost and the balance from validated details and a fresh account, the
/// plugin's name from its manifest. Plugin-supplied text (the title) is plain
/// text, cut to a few lines. There is no remember-my-choice control.
class SpendConfirmationSheet extends StatefulWidget {
  const SpendConfirmationSheet({
    super.key,
    required this.sheet,
    required this.trust,
    this.states,
    this.armDelay = spendConfirmArmDelay,
  });

  final ConfirmationSheet sheet;

  /// The host's own trust level for the installed plugin (never a plugin
  /// string): first-party or unverified, as the Plugins screens show it.
  final PluginTrust trust;

  /// The controller's changes; the sheet closes (spending nothing) as soon
  /// as the state is no longer the confirming one.
  final Stream<AcquisitionState>? states;

  final Duration armDelay;

  @override
  State<SpendConfirmationSheet> createState() => _SpendConfirmationSheetState();
}

class _SpendConfirmationSheetState extends State<SpendConfirmationSheet>
    with WidgetsBindingObserver {
  Timer? _arm;
  StreamSubscription<AcquisitionState>? _states;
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
    _states = widget.states?.listen((s) {
      if (s is! AcquisitionConfirming) _close();
    }, onDone: _close);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Focus starts on Cancel; this makes sure the cost is heard first.
      announceToScreenReader(context, _summary);
    });
  }

  @override
  void dispose() {
    _arm?.cancel();
    unawaited(_states?.cancel());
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
    if (_closing || !mounted) return;
    // A route that is already leaving (barrier tap, back, swipe) must not be
    // popped again: that would pop the screen under the sheet.
    if (ModalRoute.of(context)?.isActive != true) return;
    _closing = true;
    _arm?.cancel();
    Navigator.of(context).pop(false);
  }

  void _confirm() {
    if (_closing || !_armed || ModalRoute.of(context)?.isActive != true) {
      return;
    }
    _closing = true;
    Navigator.of(context).pop(true);
  }

  String get _summary => [
    widget.sheet.question,
    'Plugin: ${trustBadgeLabel(widget.trust)}.',
    if (widget.sheet.notice case final notice?) '$notice.',
    ?widget.sheet.warning,
    widget.sheet.balanceText,
  ].join(' ');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final sheet = widget.sheet;
    final muted = theme.textTheme.bodyMedium?.copyWith(color: palette.muted);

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
                  key: spendSummaryKey,
                  container: true,
                  label: _summary,
                  excludeSemantics: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          sheet.question,
                          maxLines: 6,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                      const SizedBox(height: GolpoSpacing.sm),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TrustBadge(trust: widget.trust),
                      ),
                      if (sheet.notice case final notice?) ...[
                        const SizedBox(height: GolpoSpacing.md),
                        Text(
                          notice,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: palette.accent,
                          ),
                        ),
                      ],
                      if (sheet.warning case final warning?) ...[
                        const SizedBox(height: GolpoSpacing.md),
                        Text(
                          warning,
                          style: muted?.copyWith(color: palette.danger),
                        ),
                      ],
                      const SizedBox(height: GolpoSpacing.md),
                      Text(sheet.balanceText, style: muted),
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
                  key: spendCancelKey,
                  autofocus: true,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(_minTarget, _minTarget),
                  ),
                  onPressed: _close,
                  child: Text(
                    ConfirmationStrings.cancel,
                    textAlign: TextAlign.center,
                    semanticsLabel: sheet.cancelLabel,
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
                    ConfirmationStrings.confirm,
                    textAlign: TextAlign.center,
                    semanticsLabel: sheet.confirmLabel,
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
