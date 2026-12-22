// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['chapter-matching', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_user_picks_chapter_in_the_text_contents_while_audio_is_in_chapter.dart';
import './../../../steps/the_reader_shows_chapter_and_the_indicator_is_shown_as_off.dart';

void main() {
  group('''Leaving follow mode''', () {
    testWidgets('''Navigate to another chapter''', (tester) async {
      await theUserPicksChapterInTheTextContentsWhileAudioIsInChapter(
        tester,
        10,
        4,
      );
      await theReaderShowsChapterAndTheIndicatorIsShownAsOff(
        tester,
        10,
        'Estimated position',
      );
    }, tags: ['wip']);
  });
}
