import 'package:flutter_test/flutter_test.dart';

import '../support/text_panel_checks.dart';

/// Usage: the followed line is above the panel
Future<void> theFollowedLineIsAboveThePanel(WidgetTester tester) async {
  expect(textPanelScenario.followedBottoms, isNotEmpty);
  expect(
    textPanelScenario.followedBottoms,
    everyElement(lessThanOrEqualTo(coveredTop(tester))),
  );
}
