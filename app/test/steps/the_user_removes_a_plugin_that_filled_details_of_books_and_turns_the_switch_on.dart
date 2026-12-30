import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_details_removal_harness.dart';

/// Usage: the user removes a plugin that filled details of {3} books and turns the switch on
Future<void> theUserRemovesAPluginThatFilledDetailsOfBooksAndTurnsTheSwitchOn(
  WidgetTester tester,
  num param1,
) => removePluginWithDetailsSwitchOn(tester, param1.toInt());
