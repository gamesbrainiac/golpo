import 'package:flutter_test/flutter_test.dart';

import '../support/sign_in_harness.dart';

/// Usage: no cookies for that domain are returned to the plugin
Future<void> noCookiesForThatDomainAreReturnedToThePlugin(
  WidgetTester tester,
) async {
  final h = signInScenario!;
  final away = signInScenarioDomain!;
  final home = h.manifest.permissions.signInDomains.first;
  // The sign-in finishes back on the sign-in domain.
  h.web.setCookie(home, 'session', 'set-by-sign-in-domain');
  await h.web.view.navigate('https://$home/done');
  await h.web.view.navigate('${h.callbackUrl}?code=abc');
  await h.settle(tester);
  expect(h.outcome, isA<Map<String, Object?>>());
  expect(h.cookies.where((c) => c['domain'] == away), isEmpty);
  expect(h.cookies.where((c) => '${c['value']}'.contains(away)), isEmpty);
  expect(h.cookies, [
    {'name': 'session', 'value': 'set-by-sign-in-domain', 'domain': home},
  ]);
  expect(h.web.readOrigins.map((o) => o.host), [home]);
}
