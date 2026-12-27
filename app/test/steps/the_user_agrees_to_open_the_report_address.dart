import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/external_link_sheet.dart';

import '../support/plugin_report_harness.dart';

/// Usage: the user agrees to open the report address
Future<void> theUserAgreesToOpenTheReportAddress(WidgetTester tester) async {
  expect(reportRig.launched, isEmpty, reason: 'nothing opens before Open');
  await answerReportSheet(tester, externalLinkOpenKey);
}
