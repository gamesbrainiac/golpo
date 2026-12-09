// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['player-ui', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_book_is_playing.dart';
import './../../../steps/the_user_drags_the_scrubber.dart';
import './../../../steps/the_times_show_the_drag_target_and_playback_seeks_on_release.dart';
import './../../../steps/the_user_is_not_dragging.dart';
import './../../../steps/audio_advances.dart';
import './../../../steps/the_scrubber_and_times_update_at_least_once_per_second.dart';
import './../../../steps/speed_is15x.dart';
import './../../../steps/the_remaining_times_are_shown.dart';
import './../../../steps/they_are_divided_by.dart';

void main() {
  group('''Scrubber''', () {
    testWidgets('''Drag preview''', (tester) async {
      await aBookIsPlaying(tester);
      await theUserDragsTheScrubber(tester);
      await theTimesShowTheDragTargetAndPlaybackSeeksOnRelease(tester);
    }, tags: ['wip']);
    testWidgets('''Position updates while playing''', (tester) async {
      await theUserIsNotDragging(tester);
      await audioAdvances(tester);
      await theScrubberAndTimesUpdateAtLeastOncePerSecond(tester);
    }, tags: ['wip']);
    testWidgets('''Remaining time uses speed''', (tester) async {
      await speedIs15x(tester);
      await theRemainingTimesAreShown(tester);
      await theyAreDividedBy(tester, 1.5);
    }, tags: ['wip']);
  });
}
