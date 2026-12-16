// The goldens are regenerated from the `app/` directory with:
//   fvm flutter test --update-goldens --tags golden \
//     test/features/audio_output/output_control_test.dart
@Tags(['audio-output'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/play_on_picker.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/player_harness.dart';
import '../../support/player_ui_harness.dart';
import '../../theme/font_loader.dart';

const _buds = OutputRoute(kind: OutputKind.bluetooth, name: 'Buds');

void main() {
  setUpAll(loadGolpoFonts);

  testWidgets('the full player Output control opens the Play on sheet', (
    tester,
  ) async {
    testPlayer.routes.route = _buds;
    await ensurePlayerOpen(tester);
    await settlePlayer(tester);
    await tester.pumpAndSettle();
    final size = tester.getSize(find.byKey(playerOutputKey));
    expect(size.width, greaterThanOrEqualTo(44));
    expect(size.height, greaterThanOrEqualTo(44));
    expect(
      byTooltipMessage('Output: Buds, Bluetooth. $outputControlHint'),
      findsOneWidget,
    );
    expect(
      nodeOf(tester, playerOutputKey).getSemanticsData().hint,
      outputControlHint,
    );
    await tester.tap(find.byKey(playerOutputKey));
    await tester.pumpAndSettle();
    expect(find.text('Play on'), findsOneWidget);
    expect(find.byKey(playOnCurrentKey), findsOneWidget);
  });

  testWidgets('the Output control works in landscape at 200 percent text', (
    tester,
  ) async {
    useDevice(tester, phone, landscape: true, textScale: 2);
    await ensurePlayerOpen(tester);
    await settlePlayer(tester);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(playerOutputKey));
    await tester.tap(find.byKey(playerOutputKey));
    await tester.pumpAndSettle();
    expect(find.text('Play on'), findsOneWidget);
  });

  testWidgets('the mini player Output icon opens the Play on sheet', (
    tester,
  ) async {
    testPlayer.routes.route = _buds;
    await ensureBookLoaded(tester);
    await tester.pumpAndSettle();
    final size = tester.getSize(find.byKey(miniPlayerOutputKey));
    expect(size.width, greaterThanOrEqualTo(44));
    expect(size.height, greaterThanOrEqualTo(44));
    await tester.tap(find.byKey(miniPlayerOutputKey));
    await tester.pumpAndSettle();
    expect(find.byKey(playOnCurrentKey), findsOneWidget);
  });

  for (final brightness in [Brightness.light, Brightness.dark]) {
    testWidgets(
      'mini player with the Output icon, ${brightness.name}',
      tags: ['golden'],
      (tester) async {
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        testPlayer.routes.route = _buds;
        await ensureBookLoaded(tester);
        await tester.pumpAndSettle();
        await expectLater(
          find.byKey(miniPlayerKey),
          matchesGoldenFile(
            'goldens/mini_player_output_${brightness.name}.png',
          ),
        );
      },
    );
  }
}
