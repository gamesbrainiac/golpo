import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: it shows the warning {'This plugin will ask for your store password and can use your credits. Only install it if you trust its author.'}
Future<void> itShowsTheWarning(WidgetTester tester, String param1) async {
  await showsInConsent(tester, param1);
}
