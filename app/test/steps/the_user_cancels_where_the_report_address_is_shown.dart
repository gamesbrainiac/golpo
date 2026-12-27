import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/external_link_sheet.dart';

import '../support/plugin_report_harness.dart';

/// Usage: the user cancels where the report address is shown
Future<void> theUserCancelsWhereTheReportAddressIsShown(
  WidgetTester tester,
) async {
  await answerReportSheet(tester, externalLinkCancelKey);
}
