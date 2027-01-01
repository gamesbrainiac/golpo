import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/downloads_section.dart';
import 'package:golpo/features/settings/overview/settings_section_page.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:golpo/features/settings/overview/settings_state_text.dart';

import '../support/settings_overview_harness.dart';
import '../support/settings_section.dart';

/// Usage: the listener turns {'Download over Wi-Fi only'} off on the Downloads page and goes back
Future<void> theListenerTurnsOffOnTheDownloadsPageAndGoesBack(
  WidgetTester tester,
  String param1,
) async {
  await openFullOverview(tester);
  expect(
    settingsStateLine(tester, SettingsSection.downloads),
    downloadsWifiState,
  );
  await openSettingsSection(tester, SettingsSection.downloads);
  expect(find.text(param1), findsOneWidget);
  await tester.tap(find.byKey(wifiOnlySwitchKey));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(settingsSectionBackKey));
  await tester.pumpAndSettle();
}
