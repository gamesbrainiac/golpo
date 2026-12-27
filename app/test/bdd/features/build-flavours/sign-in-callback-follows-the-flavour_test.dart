// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['build-flavours', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_store_flavour_is_running.dart';
import './../../../steps/a_plugin_with_signin_is_installed.dart';
import './../../../steps/the_plugin_reads_its_signin_callback_address.dart';
import './../../../steps/the_address_uses_the_scheme.dart';
import './../../../steps/is_the_only_plugin_scheme_the_store_build_registers_with_the_system.dart';

void main() {
  group('''Sign-in callback follows the flavour''', () {
    testWidgets('''Sign-in callback follows the flavour''', (tester) async {
      await theStoreFlavourIsRunning(tester);
      await aPluginWithSigninIsInstalled(tester);
      await thePluginReadsItsSigninCallbackAddress(tester);
      await theAddressUsesTheScheme(tester, 'golpo-plugin');
      await isTheOnlyPluginSchemeTheStoreBuildRegistersWithTheSystem(
        tester,
        'golpo-plugin',
      );
    }, tags: ['wip']);
  });
}
