// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['locate-by-listening', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/the_listener_scrolls_away_while_listening_works.dart';
import './../../../steps/it_is_said_once_that_the_text_no_longer_follows_and_the_ear_offers_which_brings_it_back.dart';

void main() {
  group('''The ear says what it took over''', () {
    testWidgets('''Screen reader without the position button''', (
      tester,
    ) async {
      await aScreenReaderIsOn(tester);
      await theListenerScrollsAwayWhileListeningWorks(tester);
      await itIsSaidOnceThatTheTextNoLongerFollowsAndTheEarOffersWhichBringsItBack(
        tester,
        'Go to the estimated position',
      );
    });
  });
}
