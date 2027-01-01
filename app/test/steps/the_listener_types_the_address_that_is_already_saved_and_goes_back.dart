import 'package:flutter_test/flutter_test.dart';

import '../support/ai_server_harness.dart';
import '../support/unsaved_input_harness.dart';

/// Usage: the listener types the address that is already saved and goes back
Future<void> theListenerTypesTheAddressThatIsAlreadySavedAndGoesBack(
  WidgetTester tester,
) async {
  // The same address in other words: typed again, with a slash at its end.
  await openTypedAiPage(tester, saved: true, address: '$homeAddress/');
  await goBackInSystem(tester);
}
