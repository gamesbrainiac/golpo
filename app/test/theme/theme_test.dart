import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'font_loader.dart';

double _width(String family, FontWeight weight) {
  final painter = TextPainter(
    text: TextSpan(
      text: 'Audiobooks in the evening',
      style: TextStyle(fontFamily: family, fontSize: 24, fontWeight: weight),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  return painter.width;
}

void main() {
  setUpAll(loadGolpoFonts);

  final themes = {
    'dark': (GolpoTheme.dark(), GolpoPalette.dark),
    'light': (GolpoTheme.light(), GolpoPalette.light),
  };
  for (final MapEntry(key: name, value: (theme, palette)) in themes.entries) {
    test('$name theme uses Sora and Inter and carries the palette', () {
      final t = theme.textTheme;
      expect(t.displayLarge!.fontFamily, 'Sora');
      expect(t.headlineMedium!.fontFamily, 'Sora');
      expect(t.titleLarge!.fontFamily, 'Sora');
      expect(t.bodyLarge!.fontFamily, 'Inter');
      expect(t.bodyMedium!.fontFamily, 'Inter');
      expect(t.labelLarge!.fontFamily, 'Inter');
      expect(theme.scaffoldBackgroundColor, palette.ground);
      expect(theme.extension<GolpoPalette>(), palette);
      expect(theme.useMaterial3, isTrue);
    });
  }

  test('variable fonts render heavier weights wider', () {
    for (final family in ['Sora', 'Inter']) {
      expect(
        _width(family, FontWeight.w700),
        greaterThan(_width(family, FontWeight.w400)),
        reason: family,
      );
    }
  });
}
