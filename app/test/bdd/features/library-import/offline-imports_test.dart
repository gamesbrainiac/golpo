// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['library-import', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_device_is_offline.dart';
import './../../../steps/the_app_is_running.dart';
import './../../../steps/i_tap_the_button.dart';
import './../../../steps/i_pick_the_file_in_the_file_picker.dart';
import './../../../steps/a_book_titled_appears_in_the_library.dart';
import './../../../steps/the_book_shows_its_embedded_metadata.dart';
import './../../../steps/i_see_no_error_message.dart';

void main() {
  group('''Imports work offline''', () {
    testWidgets('''Import in airplane mode''', (tester) async {
      await theDeviceIsOffline(tester);
      await theAppIsRunning(tester);
      await iTapTheButton(tester, 'Add books');
      await iPickTheFileInTheFilePicker(tester, 'story.m4b');
      await aBookTitledAppearsInTheLibrary(tester, 'story');
      await theBookShowsItsEmbeddedMetadata(tester, 'story');
      await iSeeNoErrorMessage(tester);
    }, tags: ['wip']);
  });
}
