// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['locate-by-listening', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_language_data_for_the_text_is_missing.dart';
import './../../../steps/the_question_about_it_stays_until_the_listener_answers_it.dart';

void main() {
  group('''Messages of the Text tab do not stay''', () {
    testWidgets('''A question stays''', (tester) async {
      await theLanguageDataForTheTextIsMissing(tester);
      await theQuestionAboutItStaysUntilTheListenerAnswersIt(tester);
    });
  });
}
