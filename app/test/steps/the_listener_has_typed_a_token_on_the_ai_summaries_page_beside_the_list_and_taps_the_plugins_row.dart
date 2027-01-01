import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';

import '../support/device_fixtures.dart';
import '../support/settings_section.dart';
import '../support/unsaved_input_harness.dart';

/// Usage: the listener has typed a token on the AI summaries page beside the list and taps the Plugins row
Future<void>
theListenerHasTypedATokenOnTheAiSummariesPageBesideTheListAndTapsThePluginsRow(
  WidgetTester tester,
) async {
  useDevice(tester, tablet, landscape: true);
  await openTypedAiPage(tester, token: typedToken);
  await tester.tap(settingsRow(SettingsSection.plugins));
  await tester.pumpAndSettle();
}
