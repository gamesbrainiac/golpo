// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['plugin-management', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/golpo_open_offers_audnexus_and_it_is_not_installed.dart';
import './../../../steps/the_user_opens.dart';
import './../../../steps/the_user_taps_install_on_the_offered_plugin.dart';
import './../../../steps/the_consent_screen_shows_the_badge_and_the_websites_of_audnexus.dart';
import './../../../steps/no_offered_plugin_is_installed.dart';
import './../../../steps/the_user_accepts_the_consent_screen.dart';
import './../../../steps/the_offered_plugin_is_installed_and_enabled.dart';

void main() {
  group('''Audnexus on the Add plugin screen''', () {
    testWidgets('''Installing Audnexus asks first''', (tester) async {
      await golpoOpenOffersAudnexusAndItIsNotInstalled(tester);
      await theUserOpens(tester, 'Add plugin');
      await theUserTapsInstallOnTheOfferedPlugin(tester, 'Audnexus');
      await theConsentScreenShowsTheBadgeAndTheWebsitesOfAudnexus(
        tester,
        'Golpo',
      );
      await noOfferedPluginIsInstalled(tester);
      await theUserAcceptsTheConsentScreen(tester);
      await theOfferedPluginIsInstalledAndEnabled(tester, 'Audnexus');
    });
  });
}
