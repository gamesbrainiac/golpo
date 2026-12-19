import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: it lists {'Search its catalogue'}
Future<void> itLists(WidgetTester tester, String param1) async {
  await showsInConsent(tester, param1);
}
