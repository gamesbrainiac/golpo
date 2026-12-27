// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['plugin-management', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_plugin_declaring_the_capabilities.dart';
import './../../../steps/the_plugin_declares_the_network_domains_and.dart';
import './../../../steps/the_plugin_does_not_use_secure_storage.dart';
import './../../../steps/the_consent_screen_is_opened.dart';
import './../../../steps/it_lists.dart';
import './../../../steps/a_plugin_declaring_the_secret_settings_labelled_and_labelled.dart';
import './../../../steps/the_plugin_declares_the_network_domains.dart';
import './../../../steps/no_text_says_that_keys_go_only_to_listed_websites.dart';
import './../../../steps/the_installed_plugin_may_contact_any_website.dart';
import './../../../steps/the_detail_screen_of_is_opened.dart';
import './../../../steps/the_access_list_says_and_explains_it.dart';
import './../../../steps/the_system_text_size_is_percent.dart';
import './../../../steps/the_anywebsite_line_and_its_explanation_are_read_as_one_item.dart';
import './../../../steps/it_reflows_without_truncating_domains_or_capability_lines.dart';

void main() {
  group('''Any-website access on the plugin screens''', () {
    testWidgets('''Consent says any website''', (tester) async {
      await aPluginDeclaringTheCapabilities(tester, 'search');
      await thePluginDeclaresTheNetworkDomainsAnd(
        tester,
        '*',
        'api.example.org',
      );
      await thePluginDoesNotUseSecureStorage(tester);
      await theConsentScreenIsOpened(tester);
      await itLists(tester, 'Can contact any website');
      await itLists(
        tester,
        'This plugin isn\'t limited to a list of websites. It can send what you type into it to any site.',
      );
      await itLists(tester, 'api.example.org');
    });
    testWidgets('''Consent names keys with any-website access''', (
      tester,
    ) async {
      await aPluginDeclaringTheSecretSettingsLabelledAndLabelled(
        tester,
        'torboxApiKey',
        'TorBox API key',
        'premiumizeApiKey',
        'Premiumize API key',
      );
      await thePluginDeclaresTheNetworkDomains(tester, '*');
      await theConsentScreenIsOpened(tester);
      await itLists(
        tester,
        'This plugin isn\'t limited to a list of websites. It can send what you type into it, including keys you enter, to any site.',
      );
      await noTextSaysThatKeysGoOnlyToListedWebsites(tester);
    });
    testWidgets('''Detail screen says any website''', (tester) async {
      await theInstalledPluginMayContactAnyWebsite(tester, 'Mock Store');
      await theDetailScreenOfIsOpened(tester, 'Mock Store');
      await theAccessListSaysAndExplainsIt(tester, 'Can contact any website');
    });
    testWidgets('''Any-website line is accessible''', (tester) async {
      await theSystemTextSizeIsPercent(tester, 200);
      await aPluginDeclaringTheCapabilities(tester, 'search');
      await thePluginDeclaresTheNetworkDomainsAnd(
        tester,
        '*',
        'api.example.org',
      );
      await theConsentScreenIsOpened(tester);
      await theAnywebsiteLineAndItsExplanationAreReadAsOneItem(tester);
      await itReflowsWithoutTruncatingDomainsOrCapabilityLines(tester);
    });
  });
}
