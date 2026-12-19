// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['book-acquisition', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_book_is_playing.dart';
import './../../../steps/the_book_detail_screen_of_from_is_open_with_the_sample.dart';
import './../../../steps/the_user_taps.dart';
import './../../../steps/the_sample_streams_with_the_controls_and_play.dart';
import './../../../steps/the_current_book_is_paused.dart';
import './../../../steps/no_sample_control_is_shown.dart';
import './../../../steps/the_book_detail_screen_of_from_is_open_with_a_sample_that_cannot_load.dart';
import './../../../steps/the_sample_control_shows.dart';
import './../../../steps/the_rest_of_the_screen_is_unaffected.dart';
import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/a_screen_reader_focuses_the_sample_control.dart';
import './../../../steps/it_reads.dart';
import './../../../steps/the_sample_control_has_a_target_of_at_least_points.dart';

void main() {
  group('''Sample playback''', () {
    testWidgets('''Sample plays''', (tester) async {
      await aBookIsPlaying(tester);
      await theBookDetailScreenOfFromIsOpenWithTheSample(
        tester,
        'Dracula',
        'Mock Store',
        'https://samples.example.org/dracula.mp3',
      );
      await theUserTaps(tester, 'Play sample');
      await theSampleStreamsWithTheControlsAndPlay(tester, 'Pause sample');
      await theCurrentBookIsPaused(tester);
    }, tags: ['wip']);
    testWidgets('''Off-allowlist sample hidden''', (tester) async {
      await theBookDetailScreenOfFromIsOpenWithTheSample(
        tester,
        'Dracula',
        'Mock Store',
        'https://elsewhere.example/dracula.mp3',
      );
      await noSampleControlIsShown(tester);
    }, tags: ['wip']);
    testWidgets('''Sample failure''', (tester) async {
      await theBookDetailScreenOfFromIsOpenWithASampleThatCannotLoad(
        tester,
        'Dracula',
        'Mock Store',
      );
      await theUserTaps(tester, 'Play sample');
      await theSampleControlShows(tester, 'Sample unavailable');
      await theRestOfTheScreenIsUnaffected(tester);
    }, tags: ['wip']);
    testWidgets('''Sample is accessible''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theBookDetailScreenOfFromIsOpenWithTheSample(
        tester,
        'Dracula',
        'Mock Store',
        'https://samples.example.org/dracula.mp3',
      );
      await aScreenReaderFocusesTheSampleControl(tester);
      await itReads(tester, 'Play sample of Dracula');
      await theSampleControlHasATargetOfAtLeastPoints(tester, 44);
    }, tags: ['wip']);
  });
}
