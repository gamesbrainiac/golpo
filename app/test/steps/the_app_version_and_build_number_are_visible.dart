import 'package:flutter_test/flutter_test.dart';

import 'package:golpo/features/settings/overview/settings_sections.dart';

import '../support/settings_section.dart';
import '../support/shell_harness.dart';

/// Usage: the app version and build number are visible
Future<void> theAppVersionAndBuildNumberAreVisible(WidgetTester tester) async {
  await openSettingsSection(tester, SettingsSection.about);
  expect(
    find.text('${testAppInfo.version} (${testAppInfo.buildNumber})'),
    findsOneWidget,
  );
}
