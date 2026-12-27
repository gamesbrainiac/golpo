// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['build-flavours', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_store_flavour_is_running.dart';
import './../../../steps/the_user_opens_about.dart';
import './../../../steps/about_shows_the_version_and_the_build_number.dart';
import './../../../steps/about_says_plugins_can_be_installed_from_links.dart';
import './../../../steps/about_mentions_no_open_distribution_channel.dart';
import './../../../steps/the_open_flavour_is_running.dart';
import './../../../steps/the_system_text_size_is_percent.dart';
import './../../../steps/the_about_text_reflows_without_truncation.dart';
import './../../../steps/every_about_action_is_at_least_points_tall.dart';

void main() {
  group('''About states the flavour''', () {
    testWidgets('''About in the store edition''', (tester) async {
      await theStoreFlavourIsRunning(tester);
      await theUserOpensAbout(tester);
      await aboutShowsTheVersionAndTheBuildNumber(tester, 'Store edition');
      await aboutSaysPluginsCanBeInstalledFromLinks(tester);
      await aboutMentionsNoOpenDistributionChannel(tester);
    });
    testWidgets('''About in the open edition''', (tester) async {
      await theOpenFlavourIsRunning(tester);
      await theUserOpensAbout(tester);
      await aboutShowsTheVersionAndTheBuildNumber(tester, 'Open edition');
      await aboutSaysPluginsCanBeInstalledFromLinks(tester);
    });
    testWidgets('''About at large text''', (tester) async {
      await theOpenFlavourIsRunning(tester);
      await theSystemTextSizeIsPercent(tester, 200);
      await theUserOpensAbout(tester);
      await theAboutTextReflowsWithoutTruncation(tester);
      await everyAboutActionIsAtLeastPointsTall(tester, 44);
    });
  });
}
