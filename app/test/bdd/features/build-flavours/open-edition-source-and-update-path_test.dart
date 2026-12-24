// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['build-flavours', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_open_android_app_was_installed_from_a_downloaded_apk.dart';
import './../../../steps/the_user_opens_about.dart';
import './../../../steps/about_says_it_was_installed_directly.dart';
import './../../../steps/about_says_updates_are_announced_in_the_app_and_published_on_the_releases_page.dart';
import './../../../steps/the_open_ios_app_is_running.dart';
import './../../../steps/about_says_updates_arrive_through_the_altstore_source.dart';
import './../../../steps/about_shows_the_source_address.dart';
import './../../../steps/the_platform_does_not_reveal_the_installer.dart';
import './../../../steps/about_omits_the_installer_line.dart';
import './../../../steps/about_shows_the_update_path.dart';

void main() {
  group('''Open edition source and update path''', () {
    testWidgets('''Android sideload''', (tester) async {
      await theOpenAndroidAppWasInstalledFromADownloadedApk(tester);
      await theUserOpensAbout(tester);
      await aboutSaysItWasInstalledDirectly(tester);
      await aboutSaysUpdatesAreAnnouncedInTheAppAndPublishedOnTheReleasesPage(
        tester,
      );
    }, tags: ['wip']);
    testWidgets('''iOS through AltStore''', (tester) async {
      await theOpenIosAppIsRunning(tester);
      await theUserOpensAbout(tester);
      await aboutSaysUpdatesArriveThroughTheAltstoreSource(tester);
      await aboutShowsTheSourceAddress(tester);
    }, tags: ['wip']);
    testWidgets('''Installer unknown''', (tester) async {
      await thePlatformDoesNotRevealTheInstaller(tester);
      await theUserOpensAbout(tester);
      await aboutOmitsTheInstallerLine(tester);
      await aboutShowsTheUpdatePath(tester);
    }, tags: ['wip']);
  });
}
