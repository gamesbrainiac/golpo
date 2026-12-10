// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['plugin-management', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/an_unsigned_plugin_package.dart';
import './../../../steps/the_consent_screen_is_opened.dart';
import './../../../steps/it_shows_the_warning.dart';
import './../../../steps/install_is_disabled_until_the_user_ticks.dart';
import './../../../steps/a_plugin_declaring_the_capabilities_and.dart';
import './../../../steps/the_plugin_declares_the_network_domains_and.dart';
import './../../../steps/the_plugin_declares_the_signin_domain.dart';
import './../../../steps/it_lists.dart';
import './../../../steps/a_plugin_declaring_the_capabilities.dart';
import './../../../steps/the_plugin_declares_the_network_domains.dart';
import './../../../steps/the_plugin_does_not_use_secure_storage.dart';
import './../../../steps/it_shows_no_securestorage_line.dart';
import './../../../steps/an_unverified_plugin_declaring_the_capabilities.dart';
import './../../../steps/the_system_text_size_is_percent.dart';
import './../../../steps/it_reflows_without_truncating_domains_or_capability_lines.dart';
import './../../../steps/the_button_tap_target_is_at_least_points.dart';

void main() {
  group('''Install consent screen''', () {
    testWidgets('''Unverified warning''', (tester) async {
      await anUnsignedPluginPackage(tester);
      await theConsentScreenIsOpened(tester);
      await itShowsTheWarning(
        tester,
        'Unverified plugin — Golpo cannot confirm who made this',
      );
      await installIsDisabledUntilTheUserTicks(tester, 'I understand the risk');
    }, tags: ['wip']);
    testWidgets('''Consent lists what the plugin can access''', (tester) async {
      await aPluginDeclaringTheCapabilitiesAnd(tester, 'search', 'account');
      await thePluginDeclaresTheNetworkDomainsAnd(
        tester,
        'api.mockstore.test',
        'cdn.mockstore.test',
      );
      await thePluginDeclaresTheSigninDomain(tester, 'login.mockstore.test');
      await theConsentScreenIsOpened(tester);
      await itLists(tester, 'Search its catalogue');
      await itLists(
        tester,
        'Sign in to your account and use credits with your confirmation',
      );
      await itLists(tester, 'api.mockstore.test');
      await itLists(tester, 'cdn.mockstore.test');
      await itLists(tester, 'Signs in at login.mockstore.test');
      await itLists(tester, 'Stores sign-in tokens securely on this device');
    }, tags: ['wip']);
    testWidgets('''Consent lists the texts capability''', (tester) async {
      await aPluginDeclaringTheCapabilities(tester, 'texts');
      await thePluginDeclaresTheNetworkDomains(tester, 'www.gutenberg.org');
      await thePluginDoesNotUseSecureStorage(tester);
      await theConsentScreenIsOpened(tester);
      await itLists(
        tester,
        'Texts: find and download ebooks to read alongside audiobooks',
      );
      await itLists(tester, 'www.gutenberg.org');
      await itShowsNoSecurestorageLine(tester);
    }, tags: ['wip']);
    testWidgets('''Unverified account plugin gets a strong warning''', (
      tester,
    ) async {
      await anUnverifiedPluginDeclaringTheCapabilities(tester, 'account');
      await theConsentScreenIsOpened(tester);
      await itShowsTheWarning(
        tester,
        'Unverified plugin — Golpo cannot confirm who made this',
      );
      await itShowsTheWarning(
        tester,
        'This plugin will ask for your store password and can use your credits. Only install it if you trust its author.',
      );
      await installIsDisabledUntilTheUserTicks(tester, 'I understand the risk');
    }, tags: ['wip']);
    testWidgets('''Consent screen supports large text''', (tester) async {
      await theSystemTextSizeIsPercent(tester, 200);
      await aPluginDeclaringTheCapabilitiesAnd(tester, 'search', 'account');
      await thePluginDeclaresTheNetworkDomainsAnd(
        tester,
        'api.mockstore.test',
        'cdn.mockstore.test',
      );
      await theConsentScreenIsOpened(tester);
      await itReflowsWithoutTruncatingDomainsOrCapabilityLines(tester);
      await theButtonTapTargetIsAtLeastPoints(tester, 'Install', 44);
      await theButtonTapTargetIsAtLeastPoints(tester, 'Cancel', 44);
    }, tags: ['wip']);
  });
}
