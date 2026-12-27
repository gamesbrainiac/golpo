import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/consent_sheet.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the user accepts the consent screen
Future<void> theUserAcceptsTheConsentScreen(WidgetTester tester) async {
  await answerConsent(tester, consentInstallKey);
}
