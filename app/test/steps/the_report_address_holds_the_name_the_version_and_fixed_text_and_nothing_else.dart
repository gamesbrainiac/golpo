import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_report_address.dart';

import '../support/plugin_report_harness.dart';

/// Usage: the report address holds the name {'Example Books'}, the version {'1.2.0'} and fixed text, and nothing else
Future<void> theReportAddressHoldsTheNameTheVersionAndFixedTextAndNothingElse(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  final address = shownReportAddress(tester);
  expect(address.replace(query: '').toString(), '$pluginReportPage?');
  // The whole text, so anything more in it fails.
  expect(address.queryParametersAll, {
    'title': ['Problem with plugin: `$param1` `$param2`'],
    'body': [
      'Plugin: `$param1`\n'
          'Version: `$param2`\n'
          '\n'
          'What went wrong?\n'
          '\n'
          'Please leave out passwords, keys and other private details.',
    ],
  });
}
