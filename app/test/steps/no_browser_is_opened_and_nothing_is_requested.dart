import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_report_harness.dart';

/// Usage: no browser is opened and nothing is requested
Future<void> noBrowserIsOpenedAndNothingIsRequested(WidgetTester tester) async {
  expect(reportRig.launched, isEmpty);
  expect(reportRig.outbound.requests, isEmpty);
}
