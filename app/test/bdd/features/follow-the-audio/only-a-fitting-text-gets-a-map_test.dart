// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['follow-the-audio', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_linked_text_belongs_to_another_book.dart';
import './../../../steps/no_map_is_kept_golpo_says_that_text_and_audio_do_not_fit_and_the_estimate_stays.dart';
import './../../../steps/a_book_is_one_long_file_without_chapters_and_its_text_has_chapters.dart';
import './../../../steps/the_map_leads_to_the_right_chapter_of_the_text_at_every_time.dart';

void main() {
  group('''Only a fitting text gets a map''', () {
    testWidgets('''The text of another book''', (tester) async {
      await theLinkedTextBelongsToAnotherBook(tester);
      await noMapIsKeptGolpoSaysThatTextAndAudioDoNotFitAndTheEstimateStays(
        tester,
      );
    }, tags: ['wip']);
    testWidgets('''One long file without chapters''', (tester) async {
      await aBookIsOneLongFileWithoutChaptersAndItsTextHasChapters(tester);
      await theMapLeadsToTheRightChapterOfTheTextAtEveryTime(tester);
    }, tags: ['wip']);
  });
}
