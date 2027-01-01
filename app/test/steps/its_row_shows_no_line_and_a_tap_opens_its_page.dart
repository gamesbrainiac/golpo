import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_server_text.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';

import '../support/settings_overview_harness.dart';
import '../support/settings_section.dart';

/// Usage: its row shows no line and a tap opens its page
Future<void> itsRowShowsNoLineAndATapOpensItsPage(WidgetTester tester) async {
  expect(settingsStateLine(tester, SettingsSection.aiSummaries), isNull);
  await openSettingsSection(tester, SettingsSection.aiSummaries);
  expect(find.text(aiServerStorageFailed), findsOneWidget);
}
