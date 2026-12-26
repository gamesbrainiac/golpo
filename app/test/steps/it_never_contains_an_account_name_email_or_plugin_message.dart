import 'package:flutter_test/flutter_test.dart';

import '../support/notification_privacy_harness.dart';

/// Usage: it never contains an account name, email or plugin message
Future<void> itNeverContainsAnAccountNameEmailOrPluginMessage(
  WidgetTester tester,
) async {
  final w = privacyWorld;
  expect(w.texts, isNotEmpty);
  for (final t in w.texts) {
    for (final secret in privateStrings) {
      expect(t, isNot(contains(secret)), reason: 'a text shows "$secret"');
    }
    expect(t, isNot(contains('@')), reason: t);
    expect(t.toLowerCase(), isNot(contains('credits')), reason: t);
  }
}
