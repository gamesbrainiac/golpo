// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['chapter-matching', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_text_tab_is_following_in_landscape.dart';
import './../../../steps/the_audio_advances.dart';
import './../../../steps/autoscroll_behaves_as_in_portrait.dart';
import './../../../steps/the_reader_is_following_in_a_paragraph_that_is_longer_than_the_page.dart';
import './../../../steps/the_audio_is_read_through_that_paragraph.dart';
import './../../../steps/the_estimated_place_stays_on_the_page.dart';

void main() {
  group('''Auto-scroll while following''', () {
    testWidgets('''Landscape''', (tester) async {
      await theTextTabIsFollowingInLandscape(tester);
      await theAudioAdvances(tester);
      await autoscrollBehavesAsInPortrait(tester);
    });
    testWidgets('''Paragraph longer than the page''', (tester) async {
      await theReaderIsFollowingInAParagraphThatIsLongerThanThePage(tester);
      await theAudioIsReadThroughThatParagraph(tester);
      await theEstimatedPlaceStaysOnThePage(tester);
    });
  });
}
