// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['playback-background', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/audio_is_routed_to_a_bluetooth_device_named.dart';
import './../../../steps/the_output_control_is_displayed.dart';
import './../../../steps/it_shows_the_bluetooth_icon_with_the_accessible_label.dart';
import './../../../steps/the_chosen_output_disconnects.dart';
import './../../../steps/the_route_changes.dart';
import './../../../steps/the_control_shows_the_icon_of_the_new_active_route.dart';

void main() {
  group('''Output route display''', () {
    testWidgets('''Show the active route''', (tester) async {
      await audioIsRoutedToABluetoothDeviceNamed(tester, 'Buds');
      await theOutputControlIsDisplayed(tester);
      await itShowsTheBluetoothIconWithTheAccessibleLabel(
        tester,
        'Output: Buds, Bluetooth',
      );
    }, tags: ['wip']);
    testWidgets('''Route disappears''', (tester) async {
      await theChosenOutputDisconnects(tester);
      await theRouteChanges(tester);
      await theControlShowsTheIconOfTheNewActiveRoute(tester);
    }, tags: ['wip']);
  });
}
