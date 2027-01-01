import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';
import '../support/unsaved_input_harness.dart';

/// Usage: Golpo asks about a typed address and token
Future<void> golpoAsksAboutATypedAddressAndToken(WidgetTester tester) async {
  ensureScreenReader(tester);
  await openTypedAiPage(tester, address: typedAddress, token: typedToken);
  await goBackInSystem(tester);
}
