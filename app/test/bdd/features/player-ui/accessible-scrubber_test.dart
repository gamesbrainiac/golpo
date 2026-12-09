// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['player-ui', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/the_scrubber_is_focused.dart';
import './../../../steps/it_speaks_the_elapsed_and_total_chapter_time.dart';
import './../../../steps/the_scrubber_is_focused_and_the_forward_interval_is_seconds.dart';
import './../../../steps/the_user_swipes_up.dart';
import './../../../steps/the_position_moves_seconds_forward.dart';

void main() {
  group('''Accessible scrubber''', () {
    testWidgets('''Read the value''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theScrubberIsFocused(tester);
      await itSpeaksTheElapsedAndTotalChapterTime(tester);
    }, tags: ['wip']);
    testWidgets('''Adjust by swipe''', (tester) async {
      await theScrubberIsFocusedAndTheForwardIntervalIsSeconds(tester, 30);
      await theUserSwipesUp(tester);
      await thePositionMovesSecondsForward(tester, 30);
    }, tags: ['wip']);
  });
}
