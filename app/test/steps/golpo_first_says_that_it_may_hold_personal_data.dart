import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/log/log_dialogs.dart';
import 'package:golpo/features/plugins/log/plugin_log_text.dart';

import '../support/plugin_log_harness.dart';

/// Usage: Golpo first says that it may hold personal data
Future<void> golpoFirstSaysThatItMayHoldPersonalData(
  WidgetTester tester,
) async {
  expect(find.text(logPersonalTitle), findsOneWidget);
  expect(scenarioLogExporter.saved, isEmpty);
  await tester.tap(find.byKey(logDialogConfirmKey));
  await tester.pumpAndSettle();
}
