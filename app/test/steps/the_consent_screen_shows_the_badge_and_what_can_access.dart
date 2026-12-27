import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/consent_sheet.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_text.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the consent screen shows the badge {'Golpo'} and what {'LibriVox'} can access
Future<void> theConsentScreenShowsTheBadgeAndWhatCanAccess(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  expect(
    find.descendant(
      of: find.byKey(consentSheetKey),
      matching: find.text(param1),
    ),
    findsWidgets,
  );
  await showsInConsent(tester, 'Install $param2?');
  await showsInConsent(tester, 'librivox.org');
  await showsInConsent(tester, anyWebsiteLine);
}
