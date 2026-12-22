import 'package:flutter_test/flutter_test.dart';

import '../support/downloads_harness.dart';

/// Usage: the user taps {'Sign in'} and completes sign-in
Future<void> theUserTapsAndCompletesSignin(
  WidgetTester tester,
  String param1,
) async {
  final s = downloadsScenario;
  s.signInResult = true;
  await openDownloadsTab(tester);
  await tester.tap(find.text(param1).first);
  await tester.pump();
  await tester.pump();
}
