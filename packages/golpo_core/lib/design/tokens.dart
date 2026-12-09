/// Design tokens for Golpo, expressed as plain Dart constants.
///
/// This library is pure Dart: colours are 32-bit ARGB integers and sizes are
/// logical-pixel doubles, so it needs no UI framework import.
library;

/// Dark "ink + amber" colour palette as ARGB integers (alpha FF).
///
/// The light variant's colours are defined by the theme task (FND-403), not
/// here.
abstract final class GolpoColors {
  /// Canonical: app background.
  static const int ground = 0xFF10131A;

  /// Canonical: cards and sheets resting on the ground.
  static const int surface = 0xFF1A1F2B;

  /// Canonical: raised elements such as pressed or elevated surfaces.
  static const int raised = 0xFF232A3A;

  /// Canonical: primary text.
  static const int text = 0xFFEEF1F6;

  /// Canonical: secondary, de-emphasised text and icons.
  static const int muted = 0xFF9AA3B5;

  /// Canonical: the amber accent used for primary actions and highlights.
  static const int accent = 0xFFF2B544;

  /// Canonical: positive state indicator.
  static const int positive = 0xFF8FE3D4;

  /// Canonical: danger or error state indicator.
  static const int danger = 0xFFFFB4A0;

  /// Content drawn on top of [accent].
  static const int onAccent = 0xFF10131A;

  /// Body text inside secondary contexts.
  static const int textSecondary = 0xFFC5CBD8;

  /// Lowest-emphasis text, such as captions and hints.
  static const int textSubtle = 0xFFB4BCCB;

  /// Long-form text in the reader view.
  static const int readerText = 0xFFDDE2EB;

  /// Hairline borders around controls.
  static const int outline = 0xFF2A3040;

  /// Stronger borders for focused or selected controls.
  static const int outlineStrong = 0xFF4A5368;

  /// Thin separators between list rows.
  static const int divider = 0xFF1E2431;

  /// Background of the bottom navigation bar.
  static const int navBackground = 0xFF141822;

  /// Top border of the bottom navigation bar.
  static const int navBorder = 0xFF262C3A;

  /// Container fill for positive status badges.
  static const int positiveContainer = 0xFF17443F;

  /// Border for danger status badges.
  static const int dangerOutline = 0xFF6B3A2E;
}

/// Spacing scale in logical pixels, from smallest to largest.
abstract final class GolpoSpacing {
  /// 2 px.
  static const double xxs = 2;

  /// 4 px.
  static const double xs = 4;

  /// 6 px.
  static const double sm = 6;

  /// 8 px.
  static const double md = 8;

  /// 12 px.
  static const double lg = 12;

  /// 14 px.
  static const double xl = 14;

  /// 16 px.
  static const double xxl = 16;

  /// 20 px.
  static const double xxxl = 20;

  /// 24 px.
  static const double huge = 24;

  /// Horizontal gutter applied to full-width screen content.
  static const double screenPadding = 20;

  /// Inner padding of cards. Not part of the scale above.
  static const double cardPadding = 14;
}

/// Corner radii in logical pixels.
abstract final class GolpoRadii {
  /// 6 px.
  static const double xs = 6;

  /// 8 px.
  static const double sm = 8;

  /// 10 px.
  static const double md = 10;

  /// 12 px.
  static const double lg = 12;

  /// 14 px.
  static const double xl = 14;

  /// 16 px, used for cards.
  static const double card = 16;

  /// 18 px, used for book covers.
  static const double cover = 18;

  /// Fully rounded ends, for pills and capsules.
  static const double pill = 999;
}

/// Component sizes in logical pixels.
abstract final class GolpoSizes {
  /// Minimum touch target edge length (accessibility guideline).
  static const double minTapTarget = 44;

  /// Height of the bottom navigation bar.
  static const double navBarHeight = 76;

  /// Width of the navigation rail on wide layouts.
  static const double navRailWidth = 104;

  /// Height of the mini player bar.
  static const double miniPlayerHeight = 60;

  /// Height of a list row.
  static const double listRowHeight = 68;

  /// Size of the primary playback control.
  static const double primaryControl = 76;

  /// Size of secondary playback controls.
  static const double secondaryControl = 56;
}

/// Font family names.
abstract final class GolpoFonts {
  /// Family used for display and headline text.
  static const String display = 'Sora';

  /// Family used for body and UI text.
  static const String body = 'Inter';
}

/// Font sizes in logical pixels, listed from largest to smallest.
abstract final class GolpoTypeScale {
  /// 30 px.
  static const double displayLarge = 30;

  /// 26 px.
  static const double displayMedium = 26;

  /// 24 px.
  static const double titleLarge = 24;

  /// 22 px.
  static const double titleMedium = 22;

  /// 16 px.
  static const double bodyLarge = 16;

  /// 15 px.
  static const double bodyMedium = 15;

  /// 14 px.
  static const double label = 14;

  /// 13 px.
  static const double bodySmall = 13;

  /// 12 px.
  static const double caption = 12;

  /// 11 px.
  static const double micro = 11;
}

/// Font weights as CSS-style numeric values.
abstract final class GolpoFontWeights {
  /// 400.
  static const int regular = 400;

  /// 500.
  static const int medium = 500;

  /// 600.
  static const int semibold = 600;

  /// 700.
  static const int bold = 700;
}
