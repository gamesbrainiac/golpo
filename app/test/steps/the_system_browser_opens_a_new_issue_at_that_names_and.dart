import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_report_harness.dart';

/// Usage: the system browser opens a new issue at {'https://github.com/gamesbrainiac/golpo/issues/new'} that names {'Example Books'} and {'1.2.0'}
Future<void> theSystemBrowserOpensANewIssueAtThatNamesAnd(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
) async {
  final opened = reportRig.launched.single;
  expect('$opened', startsWith('$param1?'));
  for (final text in opened.queryParameters.values) {
    expect(text, contains('`$param2`'));
    expect(text, contains('`$param3`'));
  }
  expect(reportRig.outbound.requests, isEmpty, reason: 'the app sends nothing');
}
