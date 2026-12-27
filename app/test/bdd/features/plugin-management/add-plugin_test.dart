// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['plugin-management', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_add_plugin_screen_is_open.dart';
import './../../../steps/the_user_scans_a_qr_code_with_the_package_url.dart';
import './../../../steps/the_host_downloads_and_validates_the_package.dart';
import './../../../steps/the_install_consent_screen_is_shown.dart';
import './../../../steps/app_storesafe_mode_is_on.dart';
import './../../../steps/the_user_opens.dart';
import './../../../steps/only_the_plugins_from_golpo_are_offered_without.dart';
import './../../../steps/no_link_qr_or_file_option_is_shown.dart';

void main() {
  group('''Add plugin screen''', () {
    testWidgets('''Install from scanned QR code''', (tester) async {
      await theAddPluginScreenIsOpen(tester);
      await theUserScansAQrCodeWithThePackageUrl(
        tester,
        'https://plugins.example.org/mock-store.golpo',
      );
      await theHostDownloadsAndValidatesThePackage(tester);
      await theInstallConsentScreenIsShown(tester);
    });
    testWidgets('''Sideload entry points hidden''', (tester) async {
      await appStoresafeModeIsOn(tester);
      await theUserOpens(tester, 'Add plugin');
      await onlyThePluginsFromGolpoAreOfferedWithout(
        tester,
        'Restore built-in plugins',
      );
      await noLinkQrOrFileOptionIsShown(tester);
    });
  });
}
