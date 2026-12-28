// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['locate-by-listening', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_text_is_following_the_audio.dart';
import './../../../steps/the_sentence_that_was_heard_is_highlighted.dart';
import './../../../steps/every_line_stands_where_it_stood_nothing_is_drawn_beside_the_text_and_only_the_found_place_was_announced.dart';

void main() {
  group('''The highlight is quiet''', () {
    testWidgets('''The text does not move''', (tester) async {
      await theTextIsFollowingTheAudio(tester);
      await theSentenceThatWasHeardIsHighlighted(tester);
      await everyLineStandsWhereItStoodNothingIsDrawnBesideTheTextAndOnlyTheFoundPlaceWasAnnounced(
        tester,
      );
    });
  });
}
