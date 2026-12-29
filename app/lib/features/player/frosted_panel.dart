import 'dart:ui' show ImageFilter;

import 'package:flutter/scheduler.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:material_ui/material_ui.dart';

// The one glass of both players (add-companion-texts tasks 2.33 and 2.35):
// the player controls stand on it while the text of the book, or the page
// above the mini player, goes on under it.

/// How strong the blur is, in logical pixels.
const double frostedPanelSigma = 12;

/// How much the panel's own colour covers what is behind it.
const double frostedPanelTint = 0.45;

/// The lightest grey that may shine through the dark glass and the darkest
/// that may shine through the light one. At the plain [frostedPanelTint] a
/// white page or a black cover would leave too little contrast. Every colour
/// channel behind the glass is held on the right side of this limit, in the
/// filter itself: the glass covers more exactly where it has to, at once and
/// without looking at the picture first, so nothing flickers or lags behind
/// while the page scrolls. With it text on the glass keeps 4.5 to 1, and the
/// muted and accent tones 3 to 1, over anything.
const Color frostedPanelDarkLimit = Color(0xFF747474);
const Color frostedPanelLightLimit = Color(0xFF909090);

/// The strength of the hairline along the upper edge.
const double _edgeStrength = 0.14;

/// The radius of the upper corners.
const double _cornerRadius = 24;

/// The panels in the tree, the newest last. Only the newest blurs: while the
/// full-screen player slides over the mini player there is one blur to draw.
final ValueNotifier<List<Object>> _panels = ValueNotifier(const []);

/// A panel for the lower edge of the screen: [child] on a tint, over a blur of
/// whatever is behind it. Solid where the system asks for high contrast.
///
/// The one [BackdropFilter] is clipped to the panel. The panel and its content
/// are repaint boundaries, so neither a ripple nor the scrubber repaints the
/// page, and the page scrolling repaints neither.
///
/// Words on the glass use the palette's full text colour; its text buttons do
/// so by themselves.
class FrostedPanel extends StatefulWidget {
  const FrostedPanel({required this.child, this.bar = false, super.key});

  final Widget child;

  /// A bar from side to side, without round corners or a hairline: the mini
  /// player, whose progress line is its edge.
  final bool bar;

  @override
  State<FrostedPanel> createState() => _FrostedPanelState();
}

class _FrostedPanelState extends State<FrostedPanel> {
  final _me = Object();

  @override
  void initState() {
    super.initState();
    _change((panels) => [...panels, _me]);
  }

  @override
  void dispose() {
    _change(
      (panels) => [
        for (final p in panels)
          if (p != _me) p,
      ],
    );
    super.dispose();
  }

  /// The tree is locked now, so the others hear of it after this frame.
  static void _change(List<Object> Function(List<Object>) next) =>
      SchedulerBinding.instance.addPostFrameCallback(
        (_) => _panels.value = next(_panels.value),
        debugLabel: 'FrostedPanel',
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final highContrast = MediaQuery.highContrastOf(context);
    final corners = widget.bar
        ? BorderRadius.zero
        : const BorderRadius.vertical(top: Radius.circular(_cornerRadius));
    final dark =
        ThemeData.estimateBrightnessForColor(palette.raised) == Brightness.dark;
    final glass = ImageFilter.compose(
      outer: ColorFilter.mode(
        dark ? frostedPanelDarkLimit : frostedPanelLightLimit,
        dark ? BlendMode.darken : BlendMode.lighten,
      ),
      inner: ImageFilter.blur(
        sigmaX: frostedPanelSigma,
        sigmaY: frostedPanelSigma,
      ),
    );
    final content = RepaintBoundary(
      child: TextButtonTheme(
        data: TextButtonThemeData(
          style: TextButton.styleFrom(foregroundColor: palette.text)
              .merge(theme.textButtonTheme.style),
        ),
        child: Material(type: MaterialType.transparency, child: widget.child),
      ),
    );
    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: corners,
        child: ValueListenableBuilder(
          valueListenable: _panels,
          child: content,
          builder: (context, panels, child) {
            final blurred =
                !highContrast && (!panels.contains(_me) || panels.last == _me);
            return BackdropFilter(
              enabled: blurred,
              filter: glass,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: blurred
                      ? palette.raised.withValues(alpha: frostedPanelTint)
                      : palette.raised,
                  borderRadius: corners,
                  border: widget.bar
                      ? null
                      : Border(
                          top: BorderSide(
                            color: highContrast
                                ? palette.text
                                : palette.text.withValues(alpha: _edgeStrength),
                          ),
                        ),
                ),
                child: child,
              ),
            );
          },
        ),
      ),
    );
  }
}
