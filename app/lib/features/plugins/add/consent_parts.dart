/// The pieces the install consent sheet and the update permission-diff sheet
/// share (tasks 6.8 and 6.9 of add-plugin-runtime): the text lines, the
/// warning box, and the "armed, closes on background or timeout" behaviour,
/// so the two sheets never differ in how they ask for a decision.
library;

import 'dart:async';

import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// A section heading, announced as a heading.
class ConsentHeading extends StatelessWidget {
  const ConsentHeading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(
      top: GolpoSpacing.xl,
      bottom: GolpoSpacing.xs,
    ),
    child: Semantics(
      header: true,
      child: Text(text, style: Theme.of(context).textTheme.titleMedium),
    ),
  );
}

/// One icon-and-text line, a single semantics node.
class ConsentLine extends StatelessWidget {
  const ConsentLine(this.text, {super.key, this.icon = Icons.check});

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final palette =
        Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark;
    return Padding(
      padding: const EdgeInsets.only(top: GolpoSpacing.sm),
      child: MergeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(icon, size: 18, color: palette.muted),
              ),
            ),
            const SizedBox(width: GolpoSpacing.md),
            Expanded(child: Text(text)),
          ],
        ),
      ),
    );
  }
}

/// A bordered warning, a single semantics node.
class ConsentWarning extends StatelessWidget {
  const ConsentWarning(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    return Padding(
      padding: const EdgeInsets.only(top: GolpoSpacing.md),
      child: MergeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: palette.danger, width: 2),
            borderRadius: BorderRadius.circular(GolpoSpacing.lg),
          ),
          child: Padding(
            padding: const EdgeInsets.all(GolpoSpacing.lg),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  child: Icon(Icons.warning_amber, color: palette.danger),
                ),
                const SizedBox(width: GolpoSpacing.md),
                Expanded(
                  child: Text(
                    text,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: palette.danger,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The behaviour of a host-owned decision sheet: the accept button stays
/// disabled for [guardArmDelay] after the sheet appears, and the sheet
/// closes (declining) when the app goes to the background and after
/// [guardCloseAfter].
mixin ConsentGuard<T extends StatefulWidget> on State<T>
    implements WidgetsBindingObserver {
  Timer? _arm;
  Timer? _expire;

  /// The accept button may be pressed (the arm delay has passed).
  bool armed = false;

  /// The sheet is closing; nothing else may be pressed.
  bool closing = false;

  Duration get guardArmDelay;
  Duration? get guardCloseAfter;

  /// Call from `initState`, after `super.initState()`.
  void startConsentGuard() {
    WidgetsBinding.instance.addObserver(this);
    if (guardArmDelay <= Duration.zero) {
      armed = true;
    } else {
      _arm = Timer(guardArmDelay, () {
        if (mounted) setState(() => armed = true);
      });
    }
    final expire = guardCloseAfter;
    if (expire != null) _expire = Timer(expire, closeSheet);
  }

  /// Call from `dispose`, before `super.dispose()`.
  void stopConsentGuard() {
    _arm?.cancel();
    _expire?.cancel();
    WidgetsBinding.instance.removeObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        closeSheet();
      case AppLifecycleState.resumed:
      case AppLifecycleState.inactive:
        break;
    }
  }

  /// Closes the sheet as a decline, once.
  void closeSheet() {
    if (closing || !mounted) return;
    closing = true;
    Navigator.of(context).pop();
  }
}
