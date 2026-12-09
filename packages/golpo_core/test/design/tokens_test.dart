import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

void main() {
  test('canonical colours match their hex values and are fully opaque', () {
    expect(GolpoColors.ground, 0xFF10131A);
    expect(GolpoColors.surface, 0xFF1A1F2B);
    expect(GolpoColors.raised, 0xFF232A3A);
    expect(GolpoColors.text, 0xFFEEF1F6);
    expect(GolpoColors.muted, 0xFF9AA3B5);
    expect(GolpoColors.accent, 0xFFF2B544);
    expect(GolpoColors.positive, 0xFF8FE3D4);
    expect(GolpoColors.danger, 0xFFFFB4A0);

    final colours = <int>[
      GolpoColors.ground,
      GolpoColors.surface,
      GolpoColors.raised,
      GolpoColors.text,
      GolpoColors.muted,
      GolpoColors.accent,
      GolpoColors.positive,
      GolpoColors.danger,
      GolpoColors.onAccent,
      GolpoColors.textSecondary,
      GolpoColors.textSubtle,
      GolpoColors.readerText,
      GolpoColors.outline,
      GolpoColors.outlineStrong,
      GolpoColors.divider,
      GolpoColors.navBackground,
      GolpoColors.navBorder,
      GolpoColors.positiveContainer,
      GolpoColors.dangerOutline,
    ];
    for (final colour in colours) {
      expect(colour >> 24, 0xFF, reason: '${colour.toRadixString(16)} opaque');
    }
  });

  test('fonts are Sora and Inter', () {
    expect(GolpoFonts.display, 'Sora');
    expect(GolpoFonts.body, 'Inter');
  });

  test('minimum tap target is at least 44', () {
    expect(GolpoSizes.minTapTarget, greaterThanOrEqualTo(44));
  });

  test('spacing and type scales are strictly ordered in declared order', () {
    // Spacing runs smallest to largest.
    final spacing = <double>[
      GolpoSpacing.xxs,
      GolpoSpacing.xs,
      GolpoSpacing.sm,
      GolpoSpacing.md,
      GolpoSpacing.lg,
      GolpoSpacing.xl,
      GolpoSpacing.xxl,
      GolpoSpacing.xxxl,
      GolpoSpacing.huge,
    ];
    for (var i = 1; i < spacing.length; i++) {
      expect(spacing[i], greaterThan(spacing[i - 1]));
    }

    // The type scale is declared largest to smallest.
    final type = <double>[
      GolpoTypeScale.displayLarge,
      GolpoTypeScale.displayMedium,
      GolpoTypeScale.titleLarge,
      GolpoTypeScale.titleMedium,
      GolpoTypeScale.bodyLarge,
      GolpoTypeScale.bodyMedium,
      GolpoTypeScale.label,
      GolpoTypeScale.bodySmall,
      GolpoTypeScale.caption,
      GolpoTypeScale.micro,
    ];
    for (var i = 1; i < type.length; i++) {
      expect(type[i], lessThan(type[i - 1]));
    }
  });
}
