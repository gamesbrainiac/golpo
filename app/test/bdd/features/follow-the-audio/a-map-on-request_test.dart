// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['follow-the-audio', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_listener_asks_for_a_map_in_the_middle_of_a_book_on_battery.dart';
import './../../../steps/the_part_from_the_listeners_place_on_is_made_first_and_the_text_follows_there_while_the_rest_is_made.dart';
import './../../../steps/the_listener_stops_a_map.dart';
import './../../../steps/the_work_ends_what_is_done_stays_usable_and_it_does_not_start_by_itself_on_battery.dart';

void main() {
  group('''A map on request''', () {
    testWidgets('''Following starts at the listener's place''', (tester) async {
      await theListenerAsksForAMapInTheMiddleOfABookOnBattery(tester);
      await thePartFromTheListenersPlaceOnIsMadeFirstAndTheTextFollowsThereWhileTheRestIsMade(
        tester,
      );
    }, tags: ['wip']);
    testWidgets('''The listener stops the work''', (tester) async {
      await theListenerStopsAMap(tester);
      await theWorkEndsWhatIsDoneStaysUsableAndItDoesNotStartByItselfOnBattery(
        tester,
      );
    }, tags: ['wip']);
  });
}
