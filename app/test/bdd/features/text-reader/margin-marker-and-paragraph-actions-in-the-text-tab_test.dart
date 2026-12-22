// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['text-reader', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_text_tab_is_open.dart';
import './../../../steps/the_user_picks_the_largest_font_size_and_widest_margins.dart';
import './../../../steps/the_marker_gutter_remains_visible.dart';
import './../../../steps/it_does_not_overlap_text.dart';
import './../../../steps/the_text_tab_is_open_on_a_paragraph_that_contains_no_link.dart';
import './../../../steps/the_user_taps_the_paragraph.dart';
import './../../../steps/an_action_sheet_offers_and_with_by_point_targets.dart';
import './../../../steps/the_sheet_dismisses_on_tap_outside.dart';

void main() {
  group('''Margin marker and paragraph actions in the Text tab''', () {
    testWidgets('''Gutter at any font size''', (tester) async {
      await theTextTabIsOpen(tester);
      await theUserPicksTheLargestFontSizeAndWidestMargins(tester);
      await theMarkerGutterRemainsVisible(tester);
      await itDoesNotOverlapText(tester);
    }, tags: ['wip']);
    testWidgets('''Tap a paragraph''', (tester) async {
      await theTextTabIsOpenOnAParagraphThatContainsNoLink(tester);
      await theUserTapsTheParagraph(tester);
      await anActionSheetOffersAndWithByPointTargets(
        tester,
        'I\'m hearing this',
        'Listen from about here',
        44,
        44,
      );
      await theSheetDismissesOnTapOutside(tester);
    }, tags: ['wip']);
  });
}
