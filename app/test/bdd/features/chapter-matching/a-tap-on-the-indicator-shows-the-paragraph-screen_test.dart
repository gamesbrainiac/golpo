// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['chapter-matching', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/following_is_off.dart';
import './../../../steps/the_user_taps_and_the_text_is_there.dart';
import './../../../steps/the_estimated_paragraph_is_highlighted_and_seconds_later_it_is_not.dart';
import './../../../steps/the_reader_is_following.dart';
import './../../../steps/the_user_taps.dart';
import './../../../steps/nothing_on_the_page_is_highlighted.dart';

void main() {
  group('''A tap on the indicator shows the paragraph''', () {
    testWidgets('''The paragraph after a tap''', (tester) async {
      await followingIsOff(tester);
      await theUserTapsAndTheTextIsThere(tester, 'Estimated position');
      await theEstimatedParagraphIsHighlightedAndSecondsLaterItIsNot(tester, 3);
    });
    testWidgets('''Nothing is highlighted when following ends''', (
      tester,
    ) async {
      await theReaderIsFollowing(tester);
      await theUserTaps(tester, 'Estimated position');
      await nothingOnThePageIsHighlighted(tester);
    });
  });
}
