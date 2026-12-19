import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the next plugin call reads {'uk'} for the setting {'region'}
Future<void> theNextPluginCallReadsForTheSetting(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  await expectPluginReads(param2, param1);
}
