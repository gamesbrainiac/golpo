import 'package:flutter_test/flutter_test.dart';

import '../support/chrome_harness.dart';

/// Usage: the user opens the text contents
Future<void> theUserOpensTheTextContents(WidgetTester tester) async {
  await chromeScenario.open.openContents(tester);
}
