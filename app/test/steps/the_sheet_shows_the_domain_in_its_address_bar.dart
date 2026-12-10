import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_sheet.dart';

import '../support/sign_in_harness.dart';

/// Usage: the sheet shows the domain {'elsewhere.example'} in its address bar
Future<void> theSheetShowsTheDomainInItsAddressBar(
  WidgetTester tester,
  String param1,
) async {
  expect(
    find.descendant(
      of: find.byKey(signInDomainBarKey),
      matching: find.text(param1),
    ),
    findsOneWidget,
  );
  final h = signInScenario!;
  expect(
    h.domainBarText(tester),
    contains('Not a sign-in site of ${h.manifest.name}'),
  );
}
