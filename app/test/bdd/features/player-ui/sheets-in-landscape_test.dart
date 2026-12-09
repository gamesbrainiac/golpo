// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['player-ui', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_phone_in_landscape_at_text_scale.dart';
import './../../../steps/the_sleep_timer_sheet_opens.dart';
import './../../../steps/the_presets_scroll_and_the_cancel_control_stays_visible.dart';
import './../../../steps/the_bookmark_sheet_is_open_in_portrait.dart';
import './../../../steps/the_phone_rotates_to_landscape.dart';
import './../../../steps/the_sheet_stays_open_and_playback_is_not_interrupted.dart';

void main() {
  group('''Sheets and pickers in landscape''', () {
    testWidgets('''Sleep timer sheet in landscape''', (tester) async {
      await aPhoneInLandscapeAtTextScale(tester, 200);
      await theSleepTimerSheetOpens(tester);
      await thePresetsScrollAndTheCancelControlStaysVisible(tester);
    }, tags: ['wip']);
    testWidgets('''Rotate with a sheet open''', (tester) async {
      await theBookmarkSheetIsOpenInPortrait(tester);
      await thePhoneRotatesToLandscape(tester);
      await theSheetStaysOpenAndPlaybackIsNotInterrupted(tester);
    }, tags: ['wip']);
  });
}
