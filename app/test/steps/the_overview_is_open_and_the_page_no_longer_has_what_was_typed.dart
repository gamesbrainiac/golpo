import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_server_screen.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:golpo/features/settings/settings_screen.dart';

import '../support/settings_section.dart';
import '../support/unsaved_input_harness.dart';

/// Usage: the overview is open and the page no longer has what was typed
Future<void> theOverviewIsOpenAndThePageNoLongerHasWhatWasTyped(
  WidgetTester tester,
) async {
  expect(find.byType(AiServerScreen), findsNothing);
  expect(find.byType(SettingsScreen), findsOneWidget);
  await openSettingsSection(tester, SettingsSection.aiSummaries);
  expectTyped(tester);
}
