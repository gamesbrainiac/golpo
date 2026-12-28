import 'dart:math' as math;

import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

// Maps a ReaderAppearance and the app theme's palette to the reader's text
// styles (add-companion-texts task 2.12).
//
// Sizes are logical pixels BEFORE the system text scale: a Text, RichText or
// SelectableText applies the MediaQuery's TextScaler on top, so the reader's
// font step multiplies with the system scale. [ReaderTextStyles.scaledSize]
// gives the product for layout maths. Colours come only from the palette's
// tokens, so the reader follows the app between dark and light.

/// Heading size multipliers of the body size, for levels 1 to 6.
const List<double> readerHeadingScale = [1.8, 1.5, 1.3, 1.15, 1.05, 1.0];

/// The families of the serif choice, first available wins. Only Sora and
/// Inter are bundled, so the serif is the platform's.
const String readerSerifFamily = 'serif';
const List<String> readerSerifFallback = [
  'Noto Serif',
  'Georgia',
  'Times New Roman',
];

/// Monospace for preformatted blocks.
const String readerMonospaceFamily = 'monospace';
const List<String> readerMonospaceFallback = ['Menlo', 'Courier New'];

/// How strong the marker of [ReaderTextStyles.highlight] is on a light and on
/// a dark page. Links have the least contrast left on it: 4.5 to 1 at 0.4 in
/// the light theme.
const double readerHighlightOnLight = 0.35;
const double readerHighlightOnDark = 0.22;

/// The reader's resolved styles for one appearance and palette.
@immutable
final class ReaderTextStyles {
  const ReaderTextStyles._({
    required this.appearance,
    required this.background,
    required this.body,
    required this.blockQuote,
    required this.preformatted,
    required this.footnote,
    required this.footnoteMarker,
    required this.caption,
    required this.link,
    required this.selectionBackground,
    required this.highlight,
    required this.headings,
    required this.horizontalMargin,
    required this.paragraphSpacing,
  });

  /// Resolves the styles of [appearance] for [palette].
  factory ReaderTextStyles.resolve(
    ReaderAppearance appearance,
    GolpoPalette palette,
  ) {
    final size = ReaderAppearance.baseFontSize * appearance.fontPercent / 100;
    final height = appearance.lineSpacing.height;
    final sans = appearance.typeface == ReaderTypeface.sans;
    TextStyle make(
      double fontSize,
      Color color, {
      double? lineHeight,
      FontWeight weight = FontWeight.w400,
      FontStyle fontStyle = FontStyle.normal,
      bool mono = false,
    }) => TextStyle(
      inherit: false,
      fontFamily: mono
          ? readerMonospaceFamily
          : sans
          ? GolpoFonts.body
          : readerSerifFamily,
      fontFamilyFallback: mono
          ? readerMonospaceFallback
          : sans
          ? const []
          : readerSerifFallback,
      fontSize: fontSize,
      fontWeight: weight,
      fontStyle: fontStyle,
      height: lineHeight ?? height,
      color: color,
    );

    final body = make(size, palette.text);
    return ReaderTextStyles._(
      appearance: appearance,
      background: palette.ground,
      body: body,
      blockQuote: make(
        size,
        palette.textSecondary,
        fontStyle: FontStyle.italic,
      ),
      preformatted: make(size * 0.85, palette.text, mono: true),
      footnote: make(size * 0.85, palette.textSecondary),
      footnoteMarker: make(
        size * 0.75,
        palette.accent,
        weight: FontWeight.w600,
      ),
      caption: make(size * 0.8, palette.textSecondary),
      link: body.copyWith(
        color: palette.accent,
        decoration: TextDecoration.underline,
        decorationColor: palette.accent,
      ),
      selectionBackground: Color.alphaBlend(
        palette.accent.withValues(alpha: 0.12),
        palette.ground,
      ),
      highlight: const Color(GolpoColors.accent).withValues(
        alpha: relativeLuminance(palette.ground) > 0.5
            ? readerHighlightOnLight
            : readerHighlightOnDark,
      ),
      headings: [
        for (final scale in readerHeadingScale)
          make(
            size * scale,
            palette.text,
            lineHeight: math.min(height, 1.3),
            weight: FontWeight.w700,
          ),
      ],
      horizontalMargin: appearance.margin.logicalPixels,
      paragraphSpacing: size * 0.6,
    );
  }

  final ReaderAppearance appearance;

  /// The page colour behind every style.
  final Color background;
  final TextStyle body;
  final TextStyle blockQuote;
  final TextStyle preformatted;

  /// Footnote and endnote bodies.
  final TextStyle footnote;

  /// The note reference mark in running text.
  final TextStyle footnoteMarker;

  /// Image captions and table notes.
  final TextStyle caption;
  final TextStyle link;

  /// The opaque colour of selected text's background; [body] stays readable
  /// on it.
  final Color selectionBackground;

  /// The colour painted over the page, behind the words of the text a tap
  /// went to: Golpo's amber, like a text marker. Every style stays readable
  /// on it.
  final Color highlight;
  final List<TextStyle> headings;

  /// Space left and right of the text, in logical pixels.
  final double horizontalMargin;

  /// Space between blocks, in logical pixels.
  final double paragraphSpacing;

  /// The style of a heading of [level], clamped to 1 to 6.
  TextStyle heading(int level) => headings[level.clamp(1, 6) - 1];

  /// Every text style with the colour it is drawn in, for contrast checks.
  Map<String, TextStyle> get all => {
    'body': body,
    'blockQuote': blockQuote,
    'preformatted': preformatted,
    'footnote': footnote,
    'footnoteMarker': footnoteMarker,
    'caption': caption,
    'link': link,
    for (var i = 0; i < headings.length; i++) 'h${i + 1}': headings[i],
  };

  /// The size [style] is drawn at under [scaler] (the system text scale).
  double scaledSize(TextStyle style, TextScaler scaler) =>
      scaler.scale(style.fontSize ?? ReaderAppearance.baseFontSize);

  /// The styles for the current appearance and theme of [context].
  static ReaderTextStyles of(
    BuildContext context,
    ReaderAppearance appearance,
  ) => ReaderTextStyles.resolve(
    appearance,
    Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark,
  );
}

/// WCAG 2.x relative luminance of [color] (alpha ignored).
double relativeLuminance(Color color) {
  double channel(double c) =>
      c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * channel(color.r) +
      0.7152 * channel(color.g) +
      0.0722 * channel(color.b);
}

/// WCAG contrast ratio between two opaque colours, 1 to 21.
double contrastRatio(Color a, Color b) {
  final la = relativeLuminance(a);
  final lb = relativeLuminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

/// The minimum contrast of body text the spec demands.
const double readerMinContrast = 4.5;
