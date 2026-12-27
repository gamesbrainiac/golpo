import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_report_harness.dart';

/// Usage: the report address has only the parameters {'title'} and {'body'}
Future<void> theReportAddressHasOnlyTheParametersAnd(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  final address = shownReportAddress(tester);
  expect(address.queryParametersAll.keys, [param1, param2]);
  expect(address.queryParametersAll.values.map((v) => v.length), [1, 1]);
  expect(address.fragment, isEmpty);
}
