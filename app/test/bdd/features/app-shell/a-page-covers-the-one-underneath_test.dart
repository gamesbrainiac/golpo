// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['app-shell', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/an_iphone_with_the_settings_tab_open.dart';
import './../../../steps/the_playback_settings_page_is_halfway_in.dart';
import './../../../steps/nothing_of_the_page_underneath_is_visible_through_it.dart';

void main() {
  group('''A page covers the one underneath''', () {
    testWidgets('''Opening a page on iPhone''', (tester) async {
      await anIphoneWithTheSettingsTabOpen(tester);
      await thePlaybackSettingsPageIsHalfwayIn(tester);
      await nothingOfThePageUnderneathIsVisibleThroughIt(tester);
    });
  });
}
