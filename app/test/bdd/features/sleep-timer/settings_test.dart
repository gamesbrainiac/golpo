// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['sleep-timer', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_user_sets_the_autoactivate_window_to2100_to0500_with_minutes.dart';
import './../../../steps/the_app_restarts.dart';
import './../../../steps/the_values_are_shown_after_a_restart.dart';
import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/the_fadeout_switch_is_focused.dart';
import './../../../steps/it_reads.dart';
import './../../../steps/the_target_is_at_least_points.dart';

void main() {
  group('''Sleep timer settings''', () {
    testWidgets('''Change the window''', (tester) async {
      await theUserSetsTheAutoactivateWindowTo2100To0500WithMinutes(tester, 45);
      await theAppRestarts(tester);
      await theValuesAreShownAfterARestart(tester);
    }, tags: ['wip']);
    testWidgets('''Settings are accessible''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theFadeoutSwitchIsFocused(tester);
      await itReads(tester, 'Fade out, on');
      await theTargetIsAtLeastPoints(tester, 44);
    }, tags: ['wip']);
  });
}
