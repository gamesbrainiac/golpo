import 'package:flutter_test/flutter_test.dart';

import '../support/downloads_harness.dart';

/// Usage: the user completes one sign-in
Future<void> theUserCompletesOneSignin(WidgetTester tester) async {
  final s = downloadsScenario;
  s.signInResult = true;
  await openDownloadsTab(tester);
  await tester.tap(find.text('Sign in').first);
  await tester.pump();
  await tester.pump();
}
