// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['player-ui', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_system_text_size_is_percent.dart';
import './../../../steps/the_player_is_opened.dart';
import './../../../steps/no_text_is_clipped_and_the_transport_controls_remain_reachable.dart';
import './../../../steps/a_by_point_screen.dart';
import './../../../steps/cover_art_shrinks_so_that_all_controls_fit.dart';

void main() {
  group('''Text scaling and small screens''', () {
    testWidgets('''Large text''', (tester) async {
      await theSystemTextSizeIsPercent(tester, 200);
      await thePlayerIsOpened(tester);
      await noTextIsClippedAndTheTransportControlsRemainReachable(tester);
    }, tags: ['wip']);
    testWidgets('''Small screen''', (tester) async {
      await aByPointScreen(tester, 320, 568);
      await thePlayerIsOpened(tester);
      await coverArtShrinksSoThatAllControlsFit(tester);
    }, tags: ['wip']);
  });
}
