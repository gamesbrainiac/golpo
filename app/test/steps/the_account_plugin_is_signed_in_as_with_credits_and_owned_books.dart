import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the account plugin {'Mock Store'} is signed in as {'Ada'} with {120} credits and {7} owned books
Future<void> theAccountPluginIsSignedInAsWithCreditsAndOwnedBooks(
  WidgetTester tester,
  String param1,
  String param2,
  num param3,
  num param4,
) async {
  pluginScenario.plugin(param1).account = signedInSnapshot(
    param2,
    param3.toInt(),
    param4.toInt(),
    const Duration(minutes: 5),
  );
}
