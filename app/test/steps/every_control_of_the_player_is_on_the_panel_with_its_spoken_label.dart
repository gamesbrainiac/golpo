import 'package:flutter_test/flutter_test.dart';

import '../support/text_panel_checks.dart';

/// Usage: every control of the player is on the panel with its spoken label
Future<void> everyControlOfThePlayerIsOnThePanelWithItsSpokenLabel(
  WidgetTester tester,
) => expectControlsOnPanel(tester);
