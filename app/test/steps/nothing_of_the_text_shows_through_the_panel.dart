import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/text_panel_checks.dart';

/// Usage: nothing of the text shows through the panel
Future<void> nothingOfTheTextShowsThroughThePanel(WidgetTester tester) async {
  expect(panelTint(tester).a, 1);
  final blur = tester.widget<BackdropFilter>(find.byType(BackdropFilter));
  expect(blur.enabled, isFalse);
}
