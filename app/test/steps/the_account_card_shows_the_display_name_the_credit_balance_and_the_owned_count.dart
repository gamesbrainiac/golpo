import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the account card shows the display name {'Ada'}, the credit balance {'120'} and the owned count {'7'}
Future<void> theAccountCardShowsTheDisplayNameTheCreditBalanceAndTheOwnedCount(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
) async {
  expectAccountCard(tester, name: param1, credits: param2, owned: param3);
}
