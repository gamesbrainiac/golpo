import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/log/log_dialogs.dart';
import 'package:golpo/features/plugins/log/log_options.dart';

import '../support/plugin_log_harness.dart';

/// Usage: the user clears the activity log and confirms
Future<void> theUserClearsTheActivityLogAndConfirms(WidgetTester tester) async {
  await pumpPluginLog(tester, scenarioLog);
  await tapLogOption(tester, logClearKey);
  await tester.tap(find.byKey(logDialogConfirmKey));
  await tester.pumpAndSettle();
}
