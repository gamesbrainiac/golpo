// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['player-ui', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_user_picks175x.dart';
import './../../../steps/playback_speed_changes_and_the_control_shows175x.dart';
import './../../../steps/the_speed_picker_is_open.dart';
import './../../../steps/the_user_chooses.dart';
import './../../../steps/the_global_default_becomes_the_chosen_speed.dart';

void main() {
  group('''Speed control''', () {
    testWidgets('''Change speed from the picker''', (tester) async {
      await theUserPicks175x(tester);
      await playbackSpeedChangesAndTheControlShows175x(tester);
    }, tags: ['wip']);
    testWidgets('''Save as default''', (tester) async {
      await theSpeedPickerIsOpen(tester);
      await theUserChooses(tester, 'Use for all books');
      await theGlobalDefaultBecomesTheChosenSpeed(tester);
    }, tags: ['wip']);
  });
}
