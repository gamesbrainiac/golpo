// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['natural-voice', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_listener_taps_before_the_first_sentence_is_heard.dart';
import './../../../steps/nothing_is_heard_afterwards_and_the_book_goes_on_if_it_was_playing.dart';

void main() {
  group('''Reading stops at once''', () {
    testWidgets('''Stopped while a sentence is being made''', (tester) async {
      await theListenerTapsBeforeTheFirstSentenceIsHeard(
        tester,
        'Stop reading',
      );
      await nothingIsHeardAfterwardsAndTheBookGoesOnIfItWasPlaying(tester);
    }, tags: ['wip']);
  });
}
