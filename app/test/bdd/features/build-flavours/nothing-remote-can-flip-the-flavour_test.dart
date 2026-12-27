// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['build-flavours', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_store_flavour_is_running.dart';
import './../../../steps/remote_content_or_a_plugin_response_asks_to_enable_openonly_features.dart';
import './../../../steps/the_request_is_ignored.dart';
import './../../../steps/the_openonly_features_remain_absent.dart';

void main() {
  group('''Nothing remote can flip the flavour''', () {
    testWidgets('''Nothing remote can flip the flavour''', (tester) async {
      await theStoreFlavourIsRunning(tester);
      await remoteContentOrAPluginResponseAsksToEnableOpenonlyFeatures(tester);
      await theRequestIsIgnored(tester);
      await theOpenonlyFeaturesRemainAbsent(tester);
    });
  });
}
