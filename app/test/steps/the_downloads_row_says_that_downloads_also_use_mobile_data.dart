import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';

import '../support/settings_overview_harness.dart';

/// Usage: the Downloads row says that downloads also use mobile data
Future<void> theDownloadsRowSaysThatDownloadsAlsoUseMobileData(
  WidgetTester tester,
) async {
  expect(
    settingsStateLine(tester, SettingsSection.downloads),
    'Also over mobile data',
  );
}
