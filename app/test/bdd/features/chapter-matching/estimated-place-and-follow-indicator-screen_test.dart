// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['chapter-matching', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_estimated_paragraph_is_on_screen.dart';
import './../../../steps/nothing_is_drawn_in_the_margin_beside_it_and_the_paragraph_text_is_not_highlighted.dart';
import './../../../steps/a_screen_reader_focuses_the_estimated_paragraph.dart';
import './../../../steps/it_reads.dart';
import './../../../steps/the_user_scrolled_far_from_the_estimate.dart';
import './../../../steps/the_estimated_paragraph_is_out_of_view.dart';
import './../../../steps/the_indicator_is_shown_as_off.dart';

void main() {
  group('''Estimated place and follow indicator''', () {
    testWidgets('''Nothing is drawn beside the paragraph''', (tester) async {
      await theEstimatedParagraphIsOnScreen(tester);
      await nothingIsDrawnInTheMarginBesideItAndTheParagraphTextIsNotHighlighted(
        tester,
      );
    });
    testWidgets('''Estimated paragraph label''', (tester) async {
      await aScreenReaderFocusesTheEstimatedParagraph(tester);
      await itReads(tester, 'Audio is about here');
    });
    testWidgets('''Estimate off screen''', (tester) async {
      await theUserScrolledFarFromTheEstimate(tester);
      await theEstimatedParagraphIsOutOfView(tester);
      await theIndicatorIsShownAsOff(tester, 'Estimated position');
    });
  });
}
