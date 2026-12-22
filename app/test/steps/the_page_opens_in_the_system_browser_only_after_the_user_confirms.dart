import 'package:flutter_test/flutter_test.dart';

import '../support/reader_harness.dart';

/// Usage: the page opens in the system browser only after the user confirms
Future<void> thePageOpensInTheSystemBrowserOnlyAfterTheUserConfirms(
  WidgetTester tester,
) async {
  final launcher = readerScenario.open.launcher;
  expect(launcher.opened, isEmpty);
  await confirmExternalSheet(tester);
  expect(launcher.opened, [Uri.parse(readerScenario.address!)]);
}
