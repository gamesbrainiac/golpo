import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_secret_row.dart';

import '../support/secret_settings_harness.dart';

/// Usage: the user taps Remove on {'Premiumize API key'} and confirms
Future<void> theUserTapsRemoveOnAndConfirms(
  WidgetTester tester,
  String param1,
) async {
  await openSecretSheet(tester, param1);
  await tapKey(tester, secretRemoveKey);
  expect(
    find.text(
      'Downloads in progress keep using this key until they finish or are cancelled.',
    ),
    findsOneWidget,
  );
  await tapKey(tester, secretRemoveConfirmKey);
}
