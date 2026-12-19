// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['companion-texts', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_book_has_a_linked_text.dart';
import './../../../steps/the_device_is_offline.dart';
import './../../../steps/the_user_opens_the_text_tab_of.dart';
import './../../../steps/the_text_opens.dart';
import './../../../steps/all_reader_controls_work.dart';
import './../../../steps/the_enabled_texts_plugin_is_shown_on_the_link_a_text_screen_for.dart';
import './../../../steps/the_link_a_text_screen_opens_for.dart';
import './../../../steps/the_plugin_sections_say.dart';
import './../../../steps/and_the_already_on_this_device_section_remain_available.dart';

void main() {
  group('''Offline behaviour''', () {
    testWidgets('''Reading offline''', (tester) async {
      await theBookHasALinkedText(tester, 'Dracula');
      await theDeviceIsOffline(tester);
      await theUserOpensTheTextTabOf(tester, 'Dracula');
      await theTextOpens(tester);
      await allReaderControlsWork(tester);
    }, tags: ['wip']);
    testWidgets('''Search offline''', (tester) async {
      await theDeviceIsOffline(tester);
      await theEnabledTextsPluginIsShownOnTheLinkATextScreenFor(
        tester,
        'Project Gutenberg',
        'Dracula',
      );
      await theLinkATextScreenOpensFor(tester, 'Dracula');
      await thePluginSectionsSay(tester, 'Offline');
      await andTheAlreadyOnThisDeviceSectionRemainAvailable(
        tester,
        'Choose a file',
      );
    }, tags: ['wip']);
  });
}
