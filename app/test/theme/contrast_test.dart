import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/chrome/state_icon_button.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo/theme/golpo_theme.dart';

double _channel(double c) =>
    c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();

double _luminance(Color c) =>
    0.2126 * _channel(c.r) + 0.7152 * _channel(c.g) + 0.0722 * _channel(c.b);

double contrast(Color a, Color b) {
  final la = _luminance(a);
  final lb = _luminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  final themes = {'dark': GolpoPalette.dark, 'light': GolpoPalette.light};
  for (final MapEntry(key: name, value: p) in themes.entries) {
    final pairs = <String, (Color, Color)>{
      'text/ground': (p.text, p.ground),
      'text/surface': (p.text, p.surface),
      'text/raised': (p.text, p.raised),
      'muted/ground': (p.muted, p.ground),
      'muted/surface': (p.muted, p.surface),
      'textSecondary/ground': (p.textSecondary, p.ground),
      'onAccent/accent': (p.onAccent, p.accent),
      'accent/ground': (p.accent, p.ground),
      'danger/surface': (p.danger, p.surface),
      'positive/surface': (p.positive, p.surface),
      'onPlaying/playing': (p.onPlaying, p.playing),
      'onPlayingSecondary/playing': (p.onPlayingSecondary, p.playing),
    };
    for (final MapEntry(key: pair, value: (fg, bg)) in pairs.entries) {
      test('$name $pair has at least 4.5:1 contrast', () {
        final ratio = contrast(fg, bg);
        expect(ratio, greaterThanOrEqualTo(4.5), reason: '$ratio');
      });
    }
    test('$name progress bar of the highlighted book stands out', () {
      expect(contrast(p.onPlaying, p.playingTrack), greaterThanOrEqualTo(3));
    });
  }

  for (final (name, theme, p) in [
    ('dark', GolpoTheme.dark(), GolpoPalette.dark),
    ('light', GolpoTheme.light(), GolpoPalette.light),
  ]) {
    test('$name red of a status icon is a red, with 4.5:1 on the page', () {
      final red = topRowRed(theme.colorScheme);
      expect(contrast(red, p.ground), greaterThanOrEqualTo(4.5));
      expect(red.r, greaterThan(red.g * 2));
      expect(red.r, greaterThan(red.b * 2));
    });
  }
}
