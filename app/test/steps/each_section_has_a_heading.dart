import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: each section has a heading
Future<void> eachSectionHasAHeading(WidgetTester tester) async {
  await expectSectionHeadings(tester);
}
