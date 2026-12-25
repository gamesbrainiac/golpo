import 'package:flutter_test/flutter_test.dart';

import '../support/about_harness.dart';

/// Usage: the About text reflows without truncation
Future<void> theAboutTextReflowsWithoutTruncation(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  expect(aboutTextTruncated(tester), isFalse);
}
