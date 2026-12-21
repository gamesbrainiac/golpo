// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['downloads', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/the_downloads_tab_shows_downloading.dart';
import './../../../steps/a_screen_reader_focuses_the_controls_of.dart';
import './../../../steps/each_control_has_a_label_naming_action_and_title_for_example.dart';
import './../../../steps/each_control_has_a_target_of_at_least_points.dart';

void main() {
  group('''Pause, resume, cancel and retry screen''', () {
    testWidgets('''Controls are accessible''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theDownloadsTabShowsDownloading(tester, 'Dracula');
      await aScreenReaderFocusesTheControlsOf(tester, 'Dracula');
      await eachControlHasALabelNamingActionAndTitleForExample(
        tester,
        'Pause Dracula',
      );
      await eachControlHasATargetOfAtLeastPoints(tester, 44);
    }, tags: ['wip']);
  });
}
