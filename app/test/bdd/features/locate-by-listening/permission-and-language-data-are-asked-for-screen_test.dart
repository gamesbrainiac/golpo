// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['locate-by-listening', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_language_is_supported_but_its_data_is_not_on_the_device.dart';
import './../../../steps/the_listener_turns_the_switch_on.dart';
import './../../../steps/a_question_says_that_the_system_downloads_the_language_data_and_nothing_is_loaded_before_the_listener_agrees.dart';
import './../../../steps/the_question_about_language_data_is_open.dart';
import './../../../steps/the_listener_cancels_or_the_device_is_offline.dart';
import './../../../steps/the_switch_stays_off_and_says_that_the_language_data_is_missing_with_a_way_to_try_again.dart';
import './../../../steps/the_system_asks_for_a_permission.dart';
import './../../../steps/the_listener_refuses_it.dart';
import './../../../steps/the_switch_is_off_says_which_permission_is_missing_and_offers_the_system_settings.dart';

void main() {
  group('''Permission and language data are asked for''', () {
    testWidgets('''Language data needs a download''', (tester) async {
      await theLanguageIsSupportedButItsDataIsNotOnTheDevice(tester);
      await theListenerTurnsTheSwitchOn(tester);
      await aQuestionSaysThatTheSystemDownloadsTheLanguageDataAndNothingIsLoadedBeforeTheListenerAgrees(
        tester,
      );
    }, tags: ['wip']);
    testWidgets('''Download refused or failed''', (tester) async {
      await theQuestionAboutLanguageDataIsOpen(tester);
      await theListenerCancelsOrTheDeviceIsOffline(tester);
      await theSwitchStaysOffAndSaysThatTheLanguageDataIsMissingWithAWayToTryAgain(
        tester,
      );
    }, tags: ['wip']);
    testWidgets('''Permission refused''', (tester) async {
      await theSystemAsksForAPermission(tester);
      await theListenerRefusesIt(tester);
      await theSwitchIsOffSaysWhichPermissionIsMissingAndOffersTheSystemSettings(
        tester,
      );
    }, tags: ['wip']);
  });
}
