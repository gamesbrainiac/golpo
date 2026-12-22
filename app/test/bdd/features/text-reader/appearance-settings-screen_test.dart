// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['text-reader', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_text_tab_is_open_with_a_paragraph_at_the_top_of_the_view.dart';
import './../../../steps/the_user_increases_the_font_size_steps.dart';
import './../../../steps/the_text_reflows_immediately.dart';
import './../../../steps/the_same_paragraph_stays_at_the_top_of_the_view.dart';
import './../../../steps/the_text_tab_is_open_in_the_dark_theme.dart';
import './../../../steps/the_app_switches_from_dark_to_light.dart';
import './../../../steps/the_reader_background_and_text_colours_switch.dart';
import './../../../steps/their_contrast_is_at_least_to.dart';

void main() {
  group('''Appearance settings in the reader''', () {
    testWidgets('''Change font size''', (tester) async {
      await theTextTabIsOpenWithAParagraphAtTheTopOfTheView(tester);
      await theUserIncreasesTheFontSizeSteps(tester, 2);
      await theTextReflowsImmediately(tester);
      await theSameParagraphStaysAtTheTopOfTheView(tester);
    }, tags: ['wip']);
    testWidgets('''Theme follows the app''', (tester) async {
      await theTextTabIsOpenInTheDarkTheme(tester);
      await theAppSwitchesFromDarkToLight(tester);
      await theReaderBackgroundAndTextColoursSwitch(tester);
      await theirContrastIsAtLeastTo(tester, 4.5, 1);
    }, tags: ['wip']);
  });
}
