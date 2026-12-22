// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['chapter-matching', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_user_opens_a_text_chapter_with_no_audio_match.dart';
import './../../../steps/it_opens_normally.dart';

void main() {
  group('''Unmatched chapters''', () {
    testWidgets('''Unmatched text chapter is readable''', (tester) async {
      await theUserOpensATextChapterWithNoAudioMatch(tester);
      await itOpensNormally(tester);
    }, tags: ['wip']);
  });
}
