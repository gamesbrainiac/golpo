import 'dart:math' as math;

import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo/widgets/covered_scroll.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Shown in place of a tab's content until the tab has something to show.
///
/// Colours come from the theme and the [GolpoPalette] extension only. The
/// title is announced as a heading, followed by the message and then the
/// optional actions.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.secondaryLabel,
    this.onSecondary,
  });

  final IconData icon;
  final String title;
  final String message;

  /// Label of the primary action. The action is shown only when this and
  /// [onAction] are both given.
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Label of a second, quieter action below the first; shown only when this
  /// and [onSecondary] are both given.
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted =
        theme.extension<GolpoPalette>()?.muted ??
        theme.colorScheme.onSurfaceVariant;
    final label = actionLabel;
    final action = onAction;

    // The mini player may cover the lower end (add-companion-texts 2.35).
    final covered = MediaQuery.paddingOf(context).bottom;

    // Centred when it fits; scrolls instead of overflowing when the window is
    // short or the text is large.
    return LayoutBuilder(
      builder: (context, constraints) => CoveredScrollView.box(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: math.max(0, constraints.maxHeight - covered),
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: _content(theme, muted, label, action),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(
    ThemeData theme,
    Color muted,
    String? label,
    VoidCallback? action,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        vertical: GolpoSpacing.huge,
        horizontal: GolpoSpacing.screenPadding,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(child: Icon(icon, size: 48, color: muted)),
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
            style: theme.textTheme.bodyMedium?.copyWith(color: muted),
          ),
          if (label != null && action != null) ...[
            const SizedBox(height: GolpoSpacing.xxl),
            FilledButton(onPressed: action, child: Text(label)),
          ],
          if ((secondaryLabel, onSecondary) case (
            final secondLabel?,
            final second?,
          )) ...[
            const SizedBox(height: GolpoSpacing.lg),
            OutlinedButton(onPressed: second, child: Text(secondLabel)),
          ],
        ],
      ),
    );
  }
}
