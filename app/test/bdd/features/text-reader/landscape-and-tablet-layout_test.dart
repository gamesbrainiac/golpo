// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['text-reader', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_text_tab_is_open_in_portrait_while_a_book_plays.dart';
import './../../../steps/the_device_rotates_to_landscape.dart';
import './../../../steps/the_controls_lie_on_one_slim_row_at_the_bottom_over_the_text.dart';
import './../../../steps/the_same_paragraph_stays_in_view.dart';
import './../../../steps/playback_is_not_interrupted.dart';
import './../../../steps/a12inch_tablet.dart';
import './../../../steps/the_text_tab_opens.dart';
import './../../../steps/the_text_column_does_not_exceed_characters.dart';
import './../../../steps/the_column_is_centred.dart';

void main() {
  group('''Landscape and tablet layout''', () {
    testWidgets('''Rotate on a phone''', (tester) async {
      await theTextTabIsOpenInPortraitWhileABookPlays(tester);
      await theDeviceRotatesToLandscape(tester);
      await theControlsLieOnOneSlimRowAtTheBottomOverTheText(tester);
      await theSameParagraphStaysInView(tester);
      await playbackIsNotInterrupted(tester);
    });
    testWidgets('''Tablet column''', (tester) async {
      await a12inchTablet(tester);
      await theTextTabOpens(tester);
      await theTextColumnDoesNotExceedCharacters(tester, 70);
      await theColumnIsCentred(tester);
    });
  });
}
