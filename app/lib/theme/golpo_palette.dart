import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Semantic colours for Golpo, attached to [ThemeData] as an extension.
@immutable
class GolpoPalette extends ThemeExtension<GolpoPalette> {
  const GolpoPalette({
    required this.ground,
    required this.surface,
    required this.raised,
    required this.text,
    required this.muted,
    required this.accent,
    required this.onAccent,
    required this.positive,
    required this.danger,
    required this.outline,
    required this.divider,
    required this.navBackground,
    required this.navBorder,
    required this.textSecondary,
    required this.playing,
    required this.onPlaying,
    required this.onPlayingSecondary,
    required this.playingTrack,
  });

  /// Dark palette, taken directly from the design tokens.
  static const GolpoPalette dark = GolpoPalette(
    ground: Color(GolpoColors.ground),
    surface: Color(GolpoColors.surface),
    raised: Color(GolpoColors.raised),
    text: Color(GolpoColors.text),
    muted: Color(GolpoColors.muted),
    accent: Color(GolpoColors.accent),
    onAccent: Color(GolpoColors.onAccent),
    positive: Color(GolpoColors.positive),
    danger: Color(GolpoColors.danger),
    outline: Color(GolpoColors.outline),
    divider: Color(GolpoColors.divider),
    navBackground: Color(GolpoColors.navBackground),
    navBorder: Color(GolpoColors.navBorder),
    textSecondary: Color(GolpoColors.textSecondary),
    playing: Color(0xFFF2B544),
    onPlaying: Color(0xFF10131A),
    onPlayingSecondary: Color(0xFF3A2A08),
    playingTrack: Color(0xFFC98F25),
  );

  // The values below are the LIGHT variant: warm paper, ink text and a darker
  // amber that keeps 4.5:1 contrast on paper.
  /// Light palette (not part of the shared tokens).
  static const GolpoPalette light = GolpoPalette(
    ground: Color(0xFFF7F2E8),
    surface: Color(0xFFFFFDF8),
    raised: Color(0xFFEDE5D4),
    text: Color(0xFF191D27),
    muted: Color(0xFF596274),
    accent: Color(0xFF8A5600),
    onAccent: Color(0xFFFFFFFF),
    positive: Color(0xFF0B6659),
    danger: Color(0xFFB02E17),
    outline: Color(0xFFD9CFBB),
    divider: Color(0xFFE6DDCB),
    navBackground: Color(0xFFFBF7EE),
    navBorder: Color(0xFFDDD3BF),
    textSecondary: Color(0xFF3B4354),
    playing: Color(0xFFF3C565),
    onPlaying: Color(0xFF191D27),
    onPlayingSecondary: Color(0xFF46340F),
    playingTrack: Color(0xFFD3A23F),
  );

  final Color ground;
  final Color surface;
  final Color raised;
  final Color text;
  final Color muted;
  final Color accent;
  final Color onAccent;
  final Color positive;
  final Color danger;
  final Color outline;
  final Color divider;
  final Color navBackground;
  final Color navBorder;
  final Color textSecondary;

  /// The background of the highlighted book of the library: the one in the
  /// player, or the one to continue.
  final Color playing;

  /// The title, the progress bar and the icons on [playing].
  final Color onPlaying;

  /// The second line and the percentage on [playing].
  final Color onPlayingSecondary;

  /// The rest of the progress bar on [playing].
  final Color playingTrack;

  @override
  GolpoPalette copyWith({
    Color? ground,
    Color? surface,
    Color? raised,
    Color? text,
    Color? muted,
    Color? accent,
    Color? onAccent,
    Color? positive,
    Color? danger,
    Color? outline,
    Color? divider,
    Color? navBackground,
    Color? navBorder,
    Color? textSecondary,
    Color? playing,
    Color? onPlaying,
    Color? onPlayingSecondary,
    Color? playingTrack,
  }) {
    return GolpoPalette(
      ground: ground ?? this.ground,
      surface: surface ?? this.surface,
      raised: raised ?? this.raised,
      text: text ?? this.text,
      muted: muted ?? this.muted,
      accent: accent ?? this.accent,
      onAccent: onAccent ?? this.onAccent,
      positive: positive ?? this.positive,
      danger: danger ?? this.danger,
      outline: outline ?? this.outline,
      divider: divider ?? this.divider,
      navBackground: navBackground ?? this.navBackground,
      navBorder: navBorder ?? this.navBorder,
      textSecondary: textSecondary ?? this.textSecondary,
      playing: playing ?? this.playing,
      onPlaying: onPlaying ?? this.onPlaying,
      onPlayingSecondary: onPlayingSecondary ?? this.onPlayingSecondary,
      playingTrack: playingTrack ?? this.playingTrack,
    );
  }

  @override
  GolpoPalette lerp(GolpoPalette? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return GolpoPalette(
      ground: l(ground, other.ground),
      surface: l(surface, other.surface),
      raised: l(raised, other.raised),
      text: l(text, other.text),
      muted: l(muted, other.muted),
      accent: l(accent, other.accent),
      onAccent: l(onAccent, other.onAccent),
      positive: l(positive, other.positive),
      danger: l(danger, other.danger),
      outline: l(outline, other.outline),
      divider: l(divider, other.divider),
      navBackground: l(navBackground, other.navBackground),
      navBorder: l(navBorder, other.navBorder),
      textSecondary: l(textSecondary, other.textSecondary),
      playing: l(playing, other.playing),
      onPlaying: l(onPlaying, other.onPlaying),
      onPlayingSecondary: l(onPlayingSecondary, other.onPlayingSecondary),
      playingTrack: l(playingTrack, other.playingTrack),
    );
  }
}
