import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:golpo/features/settings/settings_screen.dart';

import '../support/settings_section.dart';

/// Usage: the AI summaries page is open and going back from there does not skip the overview
Future<void>
theAiSummariesPageIsOpenAndGoingBackFromThereDoesNotSkipTheOverview(
  WidgetTester tester,
) async {
  expect(settingsPage(SettingsSection.aiSummaries), findsOneWidget);
  // The system's Back.
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
  expect(settingsPage(SettingsSection.aiSummaries), findsNothing);
  expect(find.byType(SettingsScreen), findsOneWidget);
}
