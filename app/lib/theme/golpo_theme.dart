import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Builds the Golpo [ThemeData] for dark and light.
abstract final class GolpoTheme {
  static ThemeData dark() => _build(GolpoPalette.dark, Brightness.dark);

  static ThemeData light() => _build(GolpoPalette.light, Brightness.light);

  static FontWeight _w(int value) => FontWeight.values.firstWhere(
    (w) => w.value == value,
    orElse: () => FontWeight.w400,
  );

  static TextStyle _style(
    String family,
    double size,
    int weight,
    Color color, {
    double height = 1.3,
  }) => TextStyle(
    fontFamily: family,
    fontSize: size,
    fontWeight: _w(weight),
    height: height,
    color: color,
  );

  static TextTheme _textTheme(GolpoPalette p) {
    const d = GolpoFonts.display;
    const b = GolpoFonts.body;
    const bold = GolpoFontWeights.bold;
    const semi = GolpoFontWeights.semibold;
    const med = GolpoFontWeights.medium;
    const reg = GolpoFontWeights.regular;
    return TextTheme(
      displayLarge: _style(d, GolpoTypeScale.displayLarge, bold, p.text),
      displayMedium: _style(d, GolpoTypeScale.displayMedium, bold, p.text),
      displaySmall: _style(d, GolpoTypeScale.titleLarge, bold, p.text),
      headlineLarge: _style(d, GolpoTypeScale.displayMedium, bold, p.text),
      headlineMedium: _style(d, GolpoTypeScale.titleLarge, bold, p.text),
      headlineSmall: _style(d, GolpoTypeScale.titleMedium, semi, p.text),
      titleLarge: _style(d, GolpoTypeScale.titleMedium, semi, p.text),
      titleMedium: _style(b, GolpoTypeScale.bodyLarge, semi, p.text),
      titleSmall: _style(b, GolpoTypeScale.bodyMedium, semi, p.text),
      bodyLarge: _style(b, GolpoTypeScale.bodyLarge, reg, p.text, height: 1.5),
      bodyMedium: _style(
        b,
        GolpoTypeScale.bodyMedium,
        reg,
        p.text,
        height: 1.5,
      ),
      bodySmall: _style(b, GolpoTypeScale.bodySmall, reg, p.muted),
      labelLarge: _style(b, GolpoTypeScale.label, med, p.text),
      labelMedium: _style(b, GolpoTypeScale.caption, med, p.muted),
      labelSmall: _style(b, GolpoTypeScale.micro, med, p.muted),
    );
  }

  static ThemeData _build(GolpoPalette p, Brightness brightness) {
    final scheme = ColorScheme(
      brightness: brightness,
      primary: p.accent,
      onPrimary: p.onAccent,
      secondary: p.accent,
      onSecondary: p.onAccent,
      error: p.danger,
      onError: p.ground,
      surface: p.surface,
      onSurface: p.text,
      onSurfaceVariant: p.muted,
      surfaceContainerHighest: p.raised,
      outline: p.outline,
      outlineVariant: p.divider,
    );
    final textTheme = _textTheme(p);
    const minSize = Size(GolpoSizes.minTapTarget, GolpoSizes.minTapTarget);
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(GolpoRadii.lg),
    );
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: p.ground,
      canvasColor: p.ground,
      textTheme: textTheme,
      primaryTextTheme: textTheme,
      fontFamily: GolpoFonts.body,
      dividerColor: p.divider,
      dividerTheme: DividerThemeData(color: p.divider, space: 1, thickness: 1),
      materialTapTargetSize: MaterialTapTargetSize.padded,
      extensions: [p],
      appBarTheme: AppBarTheme(
        backgroundColor: p.ground,
        foregroundColor: p.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: textTheme.titleLarge,
      ),
      cardTheme: CardThemeData(
        color: p.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GolpoRadii.card),
          side: BorderSide(color: p.outline),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: p.surface,
        side: BorderSide(color: p.outline),
        labelStyle: textTheme.labelLarge,
        shape: const StadiumBorder(),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.accent,
          foregroundColor: p.onAccent,
          minimumSize: minSize,
          shape: buttonShape,
          textStyle: textTheme.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.text,
          side: BorderSide(color: p.outline),
          minimumSize: minSize,
          shape: buttonShape,
          textStyle: textTheme.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.accent,
          minimumSize: minSize,
          shape: buttonShape,
          textStyle: textTheme.labelLarge,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(minimumSize: minSize),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: p.accent,
        linearTrackColor: p.raised,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: p.navBackground,
        height: GolpoSizes.navBarHeight,
        elevation: 0,
        surfaceTintColor: const Color(0x00000000),
        indicatorColor: p.raised,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected) ? p.accent : p.muted,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => textTheme.labelMedium!.copyWith(
            color: states.contains(WidgetState.selected) ? p.accent : p.muted,
          ),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: p.navBackground,
        minWidth: GolpoSizes.navRailWidth,
        indicatorColor: p.raised,
        selectedIconTheme: IconThemeData(color: p.accent),
        unselectedIconTheme: IconThemeData(color: p.muted),
        selectedLabelTextStyle: textTheme.labelMedium!.copyWith(
          color: p.accent,
        ),
        unselectedLabelTextStyle: textTheme.labelMedium,
      ),
    );
  }
}
