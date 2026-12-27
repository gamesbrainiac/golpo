import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:golpo/features/player/text/chrome/state_icon_button.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

// The position button in the top row of the Text tab (add-companion-texts task
// 3.11 and locate-by-listening task 6.4, spec "Text tab follows the audio
// chapter", "Turning follow back on" and "Margin marker and follow
// indicator"), and the note for a text chapter without audio.
//
// The state is shown by colour and by the shape of the icon, and is said in
// the tooltip and to a screen reader.

/// Key of the position button.
const followIndicatorKey = ValueKey('follow-indicator');

/// The screen reader action of the "Estimated position" toggle that moves to
/// the estimated paragraph (never done by itself, task 3.21).
const String followGoToEstimateLabel = 'Go to the estimated position';

/// The position button of [indicator]: accent colour while following, grey
/// while not, error colour when the audio chapter has no matching text.
/// Tapping calls [onTap]; without a matching text it calls [onExplain], as a
/// long press does.
class FollowIndicatorButton extends StatelessWidget {
  const FollowIndicatorButton({
    super.key,
    required this.indicator,
    required this.onTap,
    required this.onExplain,
    this.onGoToEstimate,
  });

  final FollowIndicator indicator;
  final VoidCallback onTap;

  /// Shows the note about the missing text.
  final VoidCallback onExplain;

  /// The screen reader action "Go to the estimated position": jumps to the
  /// estimated paragraph and follows. Offered only for the "Estimated
  /// position" toggle (null: no action).
  final VoidCallback? onGoToEstimate;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final FollowIndicator(:enabled, :on, :label) = indicator;
    final (icon, color) = switch (indicator) {
      FollowIndicator(enabled: false) => (
        Icons.wrong_location,
        topRowRed(scheme),
      ),
      FollowIndicator(on: true) => (Icons.my_location, scheme.primary),
      _ => (Icons.location_disabled, scheme.onSurfaceVariant),
    };
    final spoken = enabled ? '$label, ${on ? 'on' : 'off'}' : label;
    return StateIconButton(
      icon: Icon(icon),
      color: color,
      tooltip: spoken,
      label: spoken,
      toggled: enabled ? on : null,
      onPressed: enabled ? onTap : null,
      onExplain: enabled ? null : onExplain,
      actions: {
        if (enabled &&
            onGoToEstimate != null &&
            label == kEstimatedPositionLabel)
          const CustomSemanticsAction(label: followGoToEstimateLabel):
              onGoToEstimate!,
      },
    );
  }
}

/// The persistent note above the text for a text chapter without audio: no
/// icon says that.
class FollowNote extends StatelessWidget {
  const FollowNote({super.key, required this.text, required this.noteKey});

  final String text;

  /// The key of the note's container.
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
