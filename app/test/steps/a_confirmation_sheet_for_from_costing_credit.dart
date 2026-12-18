import 'package:flutter_test/flutter_test.dart';

import '../support/spend_sheet_harness.dart';

/// Usage: a confirmation sheet for {'Dracula'} from {'Mock Store'} costing {1} credit
///
/// Pumps a screen that opens the real confirmation sheet for the offer; the
/// sheet opens in "a screen reader focuses the confirmation sheet".
Future<void> aConfirmationSheetForFromCostingCredit(
  WidgetTester tester,
  String param1,
  String param2,
  num param3,
) => pumpSpendSheetHost(
  tester,
  title: param1,
  pluginName: param2,
  credits: param3.toInt(),
);
