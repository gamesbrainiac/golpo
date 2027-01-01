import 'package:flutter_test/flutter_test.dart';

import '../support/settings_overview_harness.dart';
import '../support/settings_section.dart';
import '../support/shell_harness.dart';

/// Usage: the listener opens the Settings tab
Future<void> theListenerOpensTheSettingsTab(WidgetTester tester) async {
  await openFullOverview(tester);
  await tester.tap(navDestination('Library'));
  await tester.pumpAndSettle();
  await openSettingsOverview(tester);
}
