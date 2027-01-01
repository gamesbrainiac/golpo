import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:golpo/features/settings/settings_screen.dart';

import '../support/settings_section.dart';

/// Usage: the Downloads page is open alone and going back shows the overview
Future<void> theDownloadsPageIsOpenAloneAndGoingBackShowsTheOverview(
  WidgetTester tester,
) async {
  expect(settingsPage(SettingsSection.downloads), findsOneWidget);
  expect(find.byType(SettingsScreen), findsNothing);
  await tester.tap(find.byTooltip('Back'));
  await tester.pumpAndSettle();
  expect(settingsPage(SettingsSection.downloads), findsNothing);
  expect(find.byType(SettingsScreen), findsOneWidget);
  expect(openSettingsRows(tester), isEmpty);
}
