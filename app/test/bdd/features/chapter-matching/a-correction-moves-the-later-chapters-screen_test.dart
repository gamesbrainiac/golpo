// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['chapter-matching', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_user_corrects_audio_chapter_of_and_the_later_chapters_move.dart';
import './../../../steps/the_screen_says_until_the_user_taps_undo_and_the_old_matches_are_back.dart';
import './../../../steps/a_screen_reader_user_corrects_a_chapter.dart';
import './../../../steps/the_number_of_moved_chapters_is_announced_and_the_changed_row_offers_the_action_without_a_time_limit.dart';

void main() {
  group('''A correction moves the later chapters, on the screen''', () {
    testWidgets('''Message and Undo''', (tester) async {
      await theUserCorrectsAudioChapterOfAndTheLaterChaptersMove(
        tester,
        12,
        24,
      );
      await theScreenSaysUntilTheUserTapsUndoAndTheOldMatchesAreBack(
        tester,
        '11 later chapters moved too',
      );
    });
    testWidgets('''Undo with a screen reader''', (tester) async {
      await aScreenReaderUserCorrectsAChapter(tester);
      await theNumberOfMovedChaptersIsAnnouncedAndTheChangedRowOffersTheActionWithoutATimeLimit(
        tester,
        'Undo this change',
      );
    });
  });
}
