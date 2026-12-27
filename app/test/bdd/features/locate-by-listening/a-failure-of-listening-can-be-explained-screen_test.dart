// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['locate-by-listening', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_audio_of_the_place_cannot_be_read.dart';
import './../../../steps/the_reason_says_that_this_audio_file_cannot_be_read_not_that_something_did_not_work.dart';
import './../../../steps/a_recognition_failed_with_a_technical_cause.dart';
import './../../../steps/the_listener_opens_the_last_attempts_in_settings.dart';
import './../../../steps/the_attempt_is_listed_with_its_time_and_cause_without_any_word_that_was_heard_and_without_the_name_of_the_book.dart';

void main() {
  group('''A failure of listening can be explained''', () {
    testWidgets('''Unreadable audio is named''', (tester) async {
      await theAudioOfThePlaceCannotBeRead(tester);
      await theReasonSaysThatThisAudioFileCannotBeReadNotThatSomethingDidNotWork(
        tester,
      );
    }, tags: ['wip']);
    testWidgets('''The last attempts''', (tester) async {
      await aRecognitionFailedWithATechnicalCause(tester);
      await theListenerOpensTheLastAttemptsInSettings(tester);
      await theAttemptIsListedWithItsTimeAndCauseWithoutAnyWordThatWasHeardAndWithoutTheNameOfTheBook(
        tester,
      );
    }, tags: ['wip']);
  });
}
