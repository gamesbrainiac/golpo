// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['locate-by-listening', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_chapter_with_one_own_and_two_automatic_points.dart';
import './../../../steps/the_listener_chooses_to_clear_its_corrections.dart';
import './../../../steps/the_question_names_corrections_and_all_are_removed_after_the_yes.dart';

void main() {
  group('''Life of automatic points''', () {
    testWidgets('''Clear both kinds''', (tester) async {
      await aChapterWithOneOwnAndTwoAutomaticPoints(tester);
      await theListenerChoosesToClearItsCorrections(tester);
      await theQuestionNamesCorrectionsAndAllAreRemovedAfterTheYes(tester, 3);
    }, tags: ['wip']);
  });
}
