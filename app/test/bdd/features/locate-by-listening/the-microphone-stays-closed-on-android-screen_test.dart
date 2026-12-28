// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['locate-by-listening', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/listening_is_on_on_an_android_device_whose_recogniser_does_not_read_the_books_audio.dart';
import './../../../steps/a_recognition_is_stopped_for_it.dart';
import './../../../steps/the_listener_reads_that_listening_was_switched_off_on_this_device_and_the_switch_cannot_be_turned_on_again.dart';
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
    testWidgets('''Another app begins to record''', (tester) async {
      await listeningIsOnOnAnAndroidDeviceWhereAnotherAppBeginsToRecord(tester);
      await aRecognitionIsStoppedForIt(tester);
      await theListenerReadsThatAnotherAppBeganToRecordAndTheSwitchStaysOn(
        tester,
      );
    });
  });
}
