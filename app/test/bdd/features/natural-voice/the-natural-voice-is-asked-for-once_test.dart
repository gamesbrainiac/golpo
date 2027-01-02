// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['natural-voice', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_listener_taps_for_the_first_time_and_the_natural_voice_is_not_on_the_device.dart';
import './../../../steps/golpo_names_the_size_and_the_source_of_the_natural_voice_and_downloads_nothing_before_the_listener_agrees.dart';
import './../../../steps/the_listener_agreed_to_the_download_and_it_is_not_finished.dart';
import './../../../steps/the_voice_of_the_device_reads_the_summary_at_once.dart';
import './../../../steps/the_listener_answered_with.dart';
import './../../../steps/the_next_summary_is_read_with_the_voice_of_the_device_without_a_question.dart';

void main() {
  group('''The natural voice is asked for once''', () {
    testWidgets('''The first reading asks''', (tester) async {
      await theListenerTapsForTheFirstTimeAndTheNaturalVoiceIsNotOnTheDevice(
        tester,
        'Read aloud',
      );
      await golpoNamesTheSizeAndTheSourceOfTheNaturalVoiceAndDownloadsNothingBeforeTheListenerAgrees(
        tester,
      );
    }, tags: ['wip']);
    testWidgets('''Reading does not wait for the download''', (tester) async {
      await theListenerAgreedToTheDownloadAndItIsNotFinished(tester);
      await theVoiceOfTheDeviceReadsTheSummaryAtOnce(tester);
    }, tags: ['wip']);
    testWidgets('''A no is remembered''', (tester) async {
      await theListenerAnsweredWith(tester, 'Use this device\'s voice');
      await theNextSummaryIsReadWithTheVoiceOfTheDeviceWithoutAQuestion(tester);
    }, tags: ['wip']);
  });
}
