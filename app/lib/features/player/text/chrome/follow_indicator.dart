import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

// The follow indicator and the unmatched note of the Text tab
// (add-companion-texts task 3.11, spec "Text tab follows the audio chapter",
// "Turning follow back on" and "Margin marker and follow indicator").
//
// The indicator is a labelled toggle: an icon, the label as text and, for the
// "Estimated position" label, the word On or Off. State is never colour
// alone. It is at least 48 points tall, wraps instead of overflowing at 200%
// text, and says its state (and, when disabled, why) to screen readers.

/// Key of the follow indicator.
const followIndicatorKey = ValueKey('follow-indicator');

/// Key of the persistent note for an audio chapter without a text.
const followNoteKey = ValueKey('follow-note');

/// The smallest touch target of the indicator.
const double _minTarget = 48;

/// The screen reader action of the "Estimated position" toggle that moves to
/// the estimated paragraph (never done by itself, task 3.21).
const String followGoToEstimateLabel = 'Go to the estimated position';

/// The word shown beside "Estimated position" when it is on.
const String followOnWord = 'On';

/// The word shown beside "Estimated position" when it is off.
const String followOffWord = 'Off';

/// The indicator of [indicator]; tapping calls [onTap] (null when disabled).
class FollowIndicatorButton extends StatelessWidget {
  const FollowIndicatorButton({
    super.key,
    required this.indicator,
    required this.onTap,
    this.onGoToEstimate,
  });

  final FollowIndicator indicator;
  final VoidCallback? onTap;

  /// The screen reader action "Go to the estimated position": jumps to the
  /// estimated paragraph and follows. Offered only for the "Estimated
  /// position" toggle (null: no action).
  final VoidCallback? onGoToEstimate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final enabled = indicator.enabled;
    final on = indicator.on;
    final showWord = enabled && indicator.label == kEstimatedPositionLabel;
    final color = enabled ? scheme.onSurface : scheme.onSurfaceVariant;
    final icon = !enabled
        ? Icons.link_off
        : on
        ? Icons.my_location
        : Icons.location_disabled;
    final spoken = !enabled
        ? indicator.label
        : '${indicator.label}, ${on ? 'on' : 'off'}';
    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      toggled: enabled ? on : null,
      label: spoken,
      onTap: enabled ? onTap : null,
      customSemanticsActions: {
        if (enabled &&
            onGoToEstimate != null &&
            indicator.label == kEstimatedPositionLabel)
          const CustomSemanticsAction(label: followGoToEstimateLabel):
              onGoToEstimate!,
      },
      excludeSemantics: true,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(_minTarget / 2),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _minTarget),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
            child: Row(
              children: [
                Icon(icon, size: 20, color: color),
                const SizedBox(width: 8),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: indicator.label),
                        if (showWord)
                          TextSpan(
                            text: '  ${on ? followOnWord : followOffWord}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                      ],
                    ),
                    style: theme.textTheme.labelLarge?.copyWith(color: color),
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

/// The persistent note above the text for an audio chapter without a match.
class FollowNote extends StatelessWidget {
  const FollowNote({
    super.key,
    required this.text,
    this.noteKey = followNoteKey,
  });

  final String text;

  /// The key of the note's container (the audio-side and text-side notes
  /// differ).
  final Key noteKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      label: text,
      excludeSemantics: true,
      child: Container(
        key: noteKey,
        width: double.infinity,
        color: theme.colorScheme.surfaceContainerHighest,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Icon(
              Icons.info_outline,
              size: 18,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
