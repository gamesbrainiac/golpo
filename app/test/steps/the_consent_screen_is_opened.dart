import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the consent screen is opened
Future<void> theConsentScreenIsOpened(WidgetTester tester) async {
  await openConsentSheet(tester);
}
