// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['chapter-matching', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/all_audio_chapters_are_matched_confidently.dart';
import './../../../steps/the_card_and_the_correction_screen_show.dart';
import './../../../steps/of_audio_chapters_are_matched_and_matches_are_uncertain.dart';
import './../../../steps/the_summary_reads_with_a_action.dart';
import './../../../steps/a_screen_reader_focuses_the_summary.dart';
import './../../../steps/it_reads_the_whole_sentence_including_the_number_to_check.dart';

void main() {
  group('''Match summary and confidence''', () {
    testWidgets('''Full match''', (tester) async {
      await allAudioChaptersAreMatchedConfidently(tester, 24);
      await theCardAndTheCorrectionScreenShow(
        tester,
        '24 of 24 audio chapters matched',
      );
    }, tags: ['wip']);
    testWidgets('''Partial match''', (tester) async {
      await ofAudioChaptersAreMatchedAndMatchesAreUncertain(tester, 20, 24, 3);
      await theSummaryReadsWithAAction(
        tester,
        '20 of 24 audio chapters matched, 3 to check',
        'Review chapter matches',
      );
    }, tags: ['wip']);
    testWidgets('''Summary is read by screen readers''', (tester) async {
      await aScreenReaderFocusesTheSummary(tester);
      await itReadsTheWholeSentenceIncludingTheNumberToCheck(tester);
    }, tags: ['wip']);
  });
}
