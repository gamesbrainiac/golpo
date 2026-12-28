import 'dart:ui' show ImageFilter;

import 'package:golpo/theme/golpo_palette.dart';
import 'package:material_ui/material_ui.dart';

// The panel the player controls stand on while the text of the book goes on
// under it (add-companion-texts task 2.33).

/// Whether the panel blurs what is behind it. Built with
/// `--dart-define=GOLPO_PANEL_BLUR=false` it is solid, to compare the frame
/// times of scrolling with and without the blur.
const bool frostedPanelBlur = bool.fromEnvironment(
  'GOLPO_PANEL_BLUR',
  defaultValue: true,
);

/// How strong the blur is, in logical pixels.
const double frostedPanelSigma = 14;

/// How much the panel's own colour covers what is behind it. At this strength
/// text on it keeps 4.5 to 1 and icons 3 to 1 over white and over black, in
/// both themes (an illustration may be either).
const double frostedPanelTint = 0.8;

/// The strength of the hairline along the upper edge.
const double _edgeStrength = 0.14;

/// The radius of the upper corners.
const double _cornerRadius = 24;

/// A panel for the lower edge of the screen: [child] on a tint, over a blur of
/// whatever is behind it. Solid where the system asks for high contrast.
///
/// The one [BackdropFilter] is clipped to the panel. The panel and its content
/// are repaint boundaries, so neither a ripple nor the scrubber repaints the
/// text, and the text scrolling repaints neither.
class FrostedPanel extends StatelessWidget {
  const FrostedPanel({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette =
        Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark;
    final highContrast = MediaQuery.highContrastOf(context);
    final blurred = frostedPanelBlur && !highContrast;
    const corners = BorderRadius.vertical(top: Radius.circular(_cornerRadius));
    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: corners,
        child: BackdropFilter(
          enabled: blurred,
          filter: ImageFilter.blur(
            sigmaX: frostedPanelSigma,
            sigmaY: frostedPanelSigma,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: blurred
                  ? palette.surface.withValues(alpha: frostedPanelTint)
                  : palette.surface,
              borderRadius: corners,
              border: Border(
                top: BorderSide(
                  color: highContrast
                      ? palette.text
                      : palette.text.withValues(alpha: _edgeStrength),
                ),
              ),
            ),
            child: RepaintBoundary(
              child: Material(type: MaterialType.transparency, child: child),
            ),
          ),
        ),
      ),
    );
  }
}
