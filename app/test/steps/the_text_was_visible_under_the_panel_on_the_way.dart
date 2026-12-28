import 'package:flutter_test/flutter_test.dart';

import '../support/text_panel_checks.dart';

/// Usage: the text was visible under the panel on the way
Future<void> theTextWasVisibleUnderThePanelOnTheWay(WidgetTester tester) async {
  expect(textPanelScenario.textUnderPanel, isTrue);
  expect(panelTint(tester).a, lessThan(1), reason: 'it shines through');
}
