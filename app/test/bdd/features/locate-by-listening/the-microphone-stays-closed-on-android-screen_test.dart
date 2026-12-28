// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['locate-by-listening', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/listening_is_on_on_an_android_device_whose_recogniser_does_not_read_the_books_audio.dart';
import './../../../steps/a_recognition_is_stopped_for_it.dart';
import './../../../steps/the_listener_reads_that_listening_was_switched_off_on_this_device_and_the_switch_cannot_be_turned_on_again.dart';
import './../../../steps/listening_is_on_on_an_android_device_whose_recogniser_once_does_not_begin_to_read_in_time.dart';
import './../../../steps/the_listener_reads_that_it_did_not_work_and_can_be_tried_again_the_switch_stays_on_and_the_next_try_works.dart';
import './../../../steps/listening_is_on_on_an_android_device_whose_recogniser_never_begins_to_read.dart';
import './../../../steps/three_recognitions_in_a_row_are_stopped_for_it.dart';
import './../../../steps/listening_is_on_on_an_android_device_where_another_app_begins_to_record.dart';
import './../../../steps/the_listener_reads_that_another_app_began_to_record_and_the_switch_stays_on.dart';

void main() {
  group('''The microphone stays closed on Android''', () {
    testWidgets('''The device does not keep to the book's audio''', (
      tester,
    ) async {
      await listeningIsOnOnAnAndroidDeviceWhoseRecogniserDoesNotReadTheBooksAudio(
        tester,
      );
      await aRecognitionIsStoppedForIt(tester);
      await theListenerReadsThatListeningWasSwitchedOffOnThisDeviceAndTheSwitchCannotBeTurnedOnAgain(
        tester,
      );
    });
    testWidgets('''The recogniser starts too slowly once''', (tester) async {
      await listeningIsOnOnAnAndroidDeviceWhoseRecogniserOnceDoesNotBeginToReadInTime(
        tester,
      );
      await aRecognitionIsStoppedForIt(tester);
      await theListenerReadsThatItDidNotWorkAndCanBeTriedAgainTheSwitchStaysOnAndTheNextTryWorks(
        tester,
      );
    });
    testWidgets('''The recogniser does not start three times in a row''', (
      tester,
    ) async {
      await listeningIsOnOnAnAndroidDeviceWhoseRecogniserNeverBeginsToRead(
        tester,
      );
      await threeRecognitionsInARowAreStoppedForIt(tester);
      await theListenerReadsThatListeningWasSwitchedOffOnThisDeviceAndTheSwitchCannotBeTurnedOnAgain(
        tester,
      );
    });
    testWidgets('''Another app begins to record''', (tester) async {
      await listeningIsOnOnAnAndroidDeviceWhereAnotherAppBeginsToRecord(tester);
      await aRecognitionIsStoppedForIt(tester);
      await theListenerReadsThatAnotherAppBeganToRecordAndTheSwitchStaysOn(
        tester,
      );
    });
  });
}
