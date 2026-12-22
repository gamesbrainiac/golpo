import 'package:flutter_test/flutter_test.dart';

import '../support/choose_audiobook_harness.dart';

/// Usage: nothing is downloaded before the user confirms
Future<void> nothingIsDownloadedBeforeTheUserConfirms(
  WidgetTester tester,
) async {
  expect(chooseScenario.link.downloads, isEmpty);
  expect(chooseScenario.link.linked, isEmpty);
}
