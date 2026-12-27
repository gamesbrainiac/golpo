import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/consent_parts.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: no text says that keys go only to listed websites
Future<void> noTextSaysThatKeysGoOnlyToListedWebsites(
  WidgetTester tester,
) async {
  expect(find.textContaining('listed above'), findsNothing);
  await showsInConsent(tester, consentKeysAnyWebsiteLine);
}
