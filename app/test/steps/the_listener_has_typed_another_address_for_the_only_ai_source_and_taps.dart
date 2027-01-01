import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_sources_view.dart';

import '../support/ai_server_harness.dart';
import '../support/unsaved_input_harness.dart';

/// Usage: the listener has typed another address for the only AI source and taps {'Add another source'}
Future<void> theListenerHasTypedAnotherAddressForTheOnlyAiSourceAndTaps(
  WidgetTester tester,
  String param1,
) async {
  expect(param1, 'Add another source');
  await openTypedAiPage(tester, saved: true, address: typedAddress);
  await tapAi(tester, aiSourceAddKey);
}
