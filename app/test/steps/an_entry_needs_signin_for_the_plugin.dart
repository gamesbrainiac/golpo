import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/outcome_notification_harness.dart';
import '../support/plugin_ui_harness.dart';

/// Usage: an entry needs sign-in for the plugin {'LibriVox'}
Future<void> anEntryNeedsSigninForThePlugin(
  WidgetTester tester,
  String param1,
) async {
  outcomeWorld.pluginId = pluginScenario.plugin(param1).id;
  await failInBackground(
    tester,
    ['Dracula'],
    reason: 'auth-required',
    fix: DownloadManager.signInFix,
  );
}
