import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/consent_sheet.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the user cancels the consent screen
Future<void> theUserCancelsTheConsentScreen(WidgetTester tester) async {
  await answerConsent(tester, consentCancelKey);
}
