import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_sheet.dart';

import '../support/sign_in_harness.dart';

/// Usage: a screen reader user opens the sign-in sheet
///
/// The screen reader is on already. Opens the plugin's sign-in with cookies
/// asked for, so the isolated web view's sheet shows.
Future<void> aScreenReaderUserOpensTheSigninSheet(WidgetTester tester) async {
  final h = signInScenario!;
  await h.pump(tester);
  final domain = h.manifest.permissions.signInDomains.first;
  await h.open(
    tester,
    url: 'https://$domain/login',
    captureCookies: const ['session'],
  );
  expect(find.byKey(signInSheetKey), findsOneWidget);
}
