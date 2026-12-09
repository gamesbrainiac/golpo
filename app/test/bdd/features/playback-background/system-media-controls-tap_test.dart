// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['playback-background', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_media_notification_or_lockscreen_card_is_shown.dart';
import './../../../steps/the_user_taps_its_body.dart';
import './../../../steps/golpo_opens_on_the_fullscreen_player_for_that_book.dart';

void main() {
  group('''Tapping the media controls''', () {
    testWidgets('''Tap opens the player''', (tester) async {
      await theMediaNotificationOrLockscreenCardIsShown(tester);
      await theUserTapsItsBody(tester);
      await golpoOpensOnTheFullscreenPlayerForThatBook(tester);
    }, tags: ['wip']);
  });
}
