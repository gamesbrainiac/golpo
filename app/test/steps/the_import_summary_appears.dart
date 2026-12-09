import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/import/import_summary_dialog.dart';

/// Usage: the import summary appears
///
/// The summary dialog is on screen, opened by the import ending.
Future<void> theImportSummaryAppears(WidgetTester tester) async {
  await tester.pumpAndSettle();
  expect(find.byKey(summaryDialogKey), findsOneWidget);
}
