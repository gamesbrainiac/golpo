import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: it announces the plugin name, trust level and enabled state together
Future<void> itAnnouncesThePluginNameTrustLevelAndEnabledStateTogether(
  WidgetTester tester,
) async {
  await expectRowAnnounced(tester);
}
