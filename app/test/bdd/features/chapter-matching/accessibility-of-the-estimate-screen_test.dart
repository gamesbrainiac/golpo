// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['chapter-matching', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_screen_reader_is_focused_on_the_text_tab_and_the_audio_advances.dart';
import './../../../steps/the_estimate_moves.dart';
import './../../../steps/focus_does_not_move_and_the_toggle_action_moves_focus_to_the_estimated_paragraph.dart';
import './../../../steps/a_screen_reader_focuses_a_paragraph.dart';
import './../../../steps/and_are_available_as_custom_actions.dart';
import './../../../steps/the_estimated_paragraph_is_paragraph.dart';
import './../../../steps/system_text_size_changes_to_percent.dart';
import './../../../steps/the_estimate_is_still_paragraph_and_it_is_brought_into_view.dart';

void main() {
  group('''Accessibility of the estimate''', () {
    testWidgets('''Jump by action''', (tester) async {
      await aScreenReaderIsFocusedOnTheTextTabAndTheAudioAdvances(tester);
      await theEstimateMoves(tester);
      await focusDoesNotMoveAndTheToggleActionMovesFocusToTheEstimatedParagraph(
        tester,
        'Estimated position',
      );
    }, tags: ['wip']);
    testWidgets('''Paragraph actions by screen reader''', (tester) async {
      await aScreenReaderFocusesAParagraph(tester);
      await andAreAvailableAsCustomActions(
        tester,
        'I\'m hearing this',
        'Listen from about here',
      );
    }, tags: ['wip']);
    testWidgets('''Text scaling''', (tester) async {
      await theEstimatedParagraphIsParagraph(tester, 35);
      await systemTextSizeChangesToPercent(tester, 200);
      await theEstimateIsStillParagraphAndItIsBroughtIntoView(tester, 35);
    }, tags: ['wip']);
  });
}
