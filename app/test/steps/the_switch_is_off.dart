import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_any_website_row.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_text.dart';
import 'package:material_ui/material_ui.dart';

import '../support/download_notification_harness.dart';

/// Usage: the switch {'Download progress'} is off
///
/// A download notification type's switch, turned off in the settings store
/// before anything posts. For {'Allow any website'}, which a plugin's page
/// shows after the user left it, that it shows as off.
Future<void> theSwitchIsOff(WidgetTester tester, String param1) async {
  if (param1 == allowAnyWebsiteLabel) {
    final shown = tester.widget<Switch>(find.byKey(accessAllowAnyWebsiteKey));
    expect(shown.value, isFalse);
    return;
  }
  final switches = await appDownloadSwitches(tester);
  await switches.setOn(downloadTypeNamed(param1), on: false);
}
