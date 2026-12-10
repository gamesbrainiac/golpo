import 'package:flutter_test/flutter_test.dart';

import '../support/sign_in_harness.dart';

/// Usage: the sign-in page navigates to the domain {'elsewhere.example'}
Future<void> theSigninPageNavigatesToTheDomain(
  WidgetTester tester,
  String param1,
) async {
  final h = signInScenario!;
  signInScenarioDomain = param1;
  final allowed = await h.web.view.navigate('https://$param1/sign-in');
  expect(allowed, isTrue, reason: 'https off the sign-in domains loads');
  // The page there sets the very cookie the plugin asked for.
  h.web.setCookie(param1, 'session', 'set-by-$param1');
  await tester.pump();
}
