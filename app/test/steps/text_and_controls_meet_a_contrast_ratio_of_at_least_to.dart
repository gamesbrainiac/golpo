import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:material_ui/material_ui.dart';

import '../support/rendered_contrast.dart';

/// Usage: text and controls meet a contrast ratio of at least {4.5} to {1}
Future<void> textAndControlsMeetAContrastRatioOfAtLeastTo(
  WidgetTester tester,
  num param1,
  num param2,
) async {
  final player = find
      .ancestor(of: find.byKey(playerCloseKey), matching: find.byType(Scaffold))
      .first;
  final palette = Theme.of(tester.element(player)).extension<GolpoPalette>()!;
  expect(palette, GolpoPalette.light, reason: 'the light theme is showing');
  final painted = paintedUnder(
    tester,
    player,
    fallbackBackground: palette.ground,
  );
  expect(painted, isNotEmpty);
  final required = param1 / param2;
  for (final p in painted) {
    // Text and the icons that are the controls: the stated ratio. Icons
    // alone elsewhere need only the 3:1 of non-text parts, so the spec's
    // ratio is applied to every text and every control glyph.
    expect(p.ratio, greaterThanOrEqualTo(required), reason: '$p');
  }
}
