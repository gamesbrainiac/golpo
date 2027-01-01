// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['follow-the-audio', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_audio_reaches_a_passage_that_is_not_in_the_text.dart';
import './../../../steps/no_sentence_is_marked_a_quiet_line_says_that_this_part_is_not_in_the_text_and_following_goes_on_after_it.dart';

void main() {
  group('''Differences between audio and text are shown honestly''', () {
    testWidgets('''The narrator reads something the text does not have''', (
      tester,
    ) async {
      await theAudioReachesAPassageThatIsNotInTheText(tester);
      await noSentenceIsMarkedAQuietLineSaysThatThisPartIsNotInTheTextAndFollowingGoesOnAfterIt(
        tester,
      );
    }, tags: ['wip']);
  });
}
