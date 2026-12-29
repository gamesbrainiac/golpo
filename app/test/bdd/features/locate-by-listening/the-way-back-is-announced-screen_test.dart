// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['locate-by-listening', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/the_listener_scrolls_away_while_listening_works.dart';
import './../../../steps/it_is_said_once_that_the_text_no_longer_follows_and_that_play_brings_it_back_and_play_does.dart';

void main() {
  group('''The way back is announced''', () {
    testWidgets('''Screen reader without the position button''', (
      tester,
    ) async {
      await aScreenReaderIsOn(tester);
      await theListenerScrollsAwayWhileListeningWorks(tester);
      await itIsSaidOnceThatTheTextNoLongerFollowsAndThatPlayBringsItBackAndPlayDoes(
        tester,
      );
    });
  });
}
