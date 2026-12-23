// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['chapter-matching', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_estimated_paragraph_is_on_screen.dart';
import './../../../steps/a_marker_appears_in_the_margin_beside_it_and_the_paragraph_text_is_not_highlighted.dart';
import './../../../steps/a_screen_reader_focuses_the_marker.dart';
import './../../../steps/it_reads.dart';
import './../../../steps/the_user_scrolled_far_from_the_estimate.dart';
import './../../../steps/the_estimated_paragraph_is_out_of_view.dart';
import './../../../steps/no_marker_is_drawn_and_the_indicator_is_shown_as_off.dart';

void main() {
  group('''Margin marker and follow indicator''', () {
    testWidgets('''Marker beside the paragraph''', (tester) async {
      await theEstimatedParagraphIsOnScreen(tester);
      await aMarkerAppearsInTheMarginBesideItAndTheParagraphTextIsNotHighlighted(
        tester,
      );
    }, tags: ['wip']);
    testWidgets('''Marker label''', (tester) async {
      await aScreenReaderFocusesTheMarker(tester);
      await itReads(tester, 'Audio is about here');
    }, tags: ['wip']);
    testWidgets('''Marker off screen''', (tester) async {
      await theUserScrolledFarFromTheEstimate(tester);
      await theEstimatedParagraphIsOutOfView(tester);
      await noMarkerIsDrawnAndTheIndicatorIsShownAsOff(
        tester,
        'Estimated position',
      );
    }, tags: ['wip']);
  });
}
