// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['follow-the-audio', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_charger_is_pulled_out_while_golpo_makes_a_map_by_itself.dart';
import './../../../steps/the_work_stops_and_goes_on_at_the_same_place_when_the_device_charges_again.dart';
import './../../../steps/the_app_is_closed_while_a_map_is_made_and_opened_again.dart';
import './../../../steps/at_most_one_minute_of_the_work_is_done_again.dart';
import './../../../steps/some_files_of_a_book_are_not_on_the_device_yet.dart';
import './../../../steps/no_map_is_made_for_the_missing_files_and_nothing_is_downloaded_for_it.dart';

void main() {
  group('''Maps are made while charging''', () {
    testWidgets('''The charger is pulled out''', (tester) async {
      await theChargerIsPulledOutWhileGolpoMakesAMapByItself(tester);
      await theWorkStopsAndGoesOnAtTheSamePlaceWhenTheDeviceChargesAgain(
        tester,
      );
    }, tags: ['wip']);
    testWidgets('''The app is closed in the middle''', (tester) async {
      await theAppIsClosedWhileAMapIsMadeAndOpenedAgain(tester);
      await atMostOneMinuteOfTheWorkIsDoneAgain(tester);
    }, tags: ['wip']);
    testWidgets('''A book that is not complete waits''', (tester) async {
      await someFilesOfABookAreNotOnTheDeviceYet(tester);
      await noMapIsMadeForTheMissingFilesAndNothingIsDownloadedForIt(tester);
    }, tags: ['wip']);
  });
}
