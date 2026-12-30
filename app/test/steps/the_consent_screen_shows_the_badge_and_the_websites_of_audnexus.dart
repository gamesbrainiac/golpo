import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/consent_sheet.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the consent screen shows the badge {'Golpo'} and the websites of Audnexus
Future<void> theConsentScreenShowsTheBadgeAndTheWebsitesOfAudnexus(
  WidgetTester tester,
  String param1,
) async {
  expect(
    find.descendant(
      of: find.byKey(consentSheetKey),
      matching: find.text(param1),
    ),
    findsWidgets,
  );
  await showsInConsent(tester, 'Install Audnexus?');
  for (final website in audnexusWebsites) {
    await showsInConsent(tester, website);
  }
}
