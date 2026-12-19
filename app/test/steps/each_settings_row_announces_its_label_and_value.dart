import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: each settings row announces its label and value
Future<void> eachSettingsRowAnnouncesItsLabelAndValue(
  WidgetTester tester,
) async {
  await expectSettingRowsSpoken(tester);
}
