// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['chapter-matching', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_user_sets_audio_chapter_to_text_chapter_and_returns.dart';
import './../../../steps/the_pair_is_saved_as_manual_and_the_summary_updates.dart';
import './../../../steps/the_user_chooses_for_the_row.dart';
import './../../../steps/that_chapter_is_unmatched_and_stays_unmatched_on_rematching.dart';
import './../../../steps/the_user_taps_and_confirms.dart';
import './../../../steps/all_manual_edits_are_discarded_and_the_automatic_match_is_restored.dart';
import './../../../steps/a_screen_reader_user_edits_a_row.dart';
import './../../../steps/each_row_announces_and_the_picker_is_operable_without_drag_gestures_at_pt_targets.dart';

void main() {
  group('''Manual correction screen''', () {
    testWidgets('''Correct a mismatch''', (tester) async {
      await theUserSetsAudioChapterToTextChapterAndReturns(tester, 5, 6);
      await thePairIsSavedAsManualAndTheSummaryUpdates(tester);
    }, tags: ['wip']);
    testWidgets('''Set no match''', (tester) async {
      await theUserChoosesForTheRow(tester, 'No match', 'Opening credits');
      await thatChapterIsUnmatchedAndStaysUnmatchedOnRematching(tester);
    }, tags: ['wip']);
    testWidgets('''Reset to automatic''', (tester) async {
      await theUserTapsAndConfirms(tester, 'Reset to automatic');
      await allManualEditsAreDiscardedAndTheAutomaticMatchIsRestored(tester);
    }, tags: ['wip']);
    testWidgets('''Correction screen is accessible''', (tester) async {
      await aScreenReaderUserEditsARow(tester);
      await eachRowAnnouncesAndThePickerIsOperableWithoutDragGesturesAtPtTargets(
        tester,
        'Audio chapter 5, Chapter 5, matched to text chapter, Chapter 5',
        44,
      );
    }, tags: ['wip']);
  });
}
