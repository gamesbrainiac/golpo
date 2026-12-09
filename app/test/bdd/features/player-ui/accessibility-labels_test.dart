// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['player-ui', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/focus_moves_over_the_transport_controls.dart';
import './../../../steps/each_is_read_with_its_action_and_interval.dart';
import './../../../steps/the_layout_is_measured.dart';
import './../../../steps/every_interactive_control_is_at_least_by_points.dart';
import './../../../steps/the_user_activates_play.dart';
import './../../../steps/the_control_label_changes_to.dart';

void main() {
  group('''Accessibility labels and targets''', () {
    testWidgets('''Labels on the main controls''', (tester) async {
      await aScreenReaderIsOn(tester);
      await focusMovesOverTheTransportControls(tester);
      await eachIsReadWithItsActionAndInterval(tester);
    }, tags: ['wip']);
    testWidgets('''Target size''', (tester) async {
      await theLayoutIsMeasured(tester);
      await everyInteractiveControlIsAtLeastByPoints(tester, 44, 44);
    }, tags: ['wip']);
    testWidgets('''Play state is announced''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theUserActivatesPlay(tester);
      await theControlLabelChangesTo(tester, 'Pause');
    }, tags: ['wip']);
  });
}
