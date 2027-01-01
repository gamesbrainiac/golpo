// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['book-summaries', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_switch_is_on_the_device_charges_and_the_server_has_an_http_address_in_the_home_network.dart';
import './../../../steps/nothing_is_sent_ahead_of_time_and_the_settings_say_that_this_needs_an_https_address.dart';

void main() {
  group('''Summaries ahead of time''', () {
    testWidgets('''Not over plain HTTP''', (tester) async {
      await theSwitchIsOnTheDeviceChargesAndTheServerHasAnHttpAddressInTheHomeNetwork(
        tester,
      );
      await nothingIsSentAheadOfTimeAndTheSettingsSayThatThisNeedsAnHttpsAddress(
        tester,
      );
    });
  });
}
