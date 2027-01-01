import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';

import '../support/player_ui_harness.dart';
import '../support/settings_overview_harness.dart';
import '../support/settings_section.dart';

/// Usage: a screen reader reaches the Downloads row
Future<void> aScreenReaderReachesTheDownloadsRow(WidgetTester tester) async {
  ensureScreenReader(tester);
  await openFullOverview(tester);
  await tester.ensureVisible(settingsRow(SettingsSection.downloads));
  await tester.pumpAndSettle();
}
