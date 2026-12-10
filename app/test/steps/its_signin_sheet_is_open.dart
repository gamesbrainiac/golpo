import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_sheet.dart';

import '../support/sign_in_harness.dart';

/// Usage: its sign-in sheet is open
Future<void> itsSigninSheetIsOpen(WidgetTester tester) async {
  final h = signInScenario!;
  await h.pump(tester);
  final domain = h.manifest.permissions.signInDomains.first;
  // Cookies are asked for, so this is the isolated web view's sheet.
  await h.open(
    tester,
    url: 'https://$domain/login',
    captureCookies: const ['session'],
  );
  expect(find.byKey(signInSheetKey), findsOneWidget);
}
