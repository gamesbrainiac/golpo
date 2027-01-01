import 'package:flutter_test/flutter_test.dart';

import '../support/device_fixtures.dart';
import '../support/unsaved_input_harness.dart';

/// Usage: the listener has typed an address and a token and turns the device
Future<void> theListenerHasTypedAnAddressAndATokenAndTurnsTheDevice(
  WidgetTester tester,
) async {
  useDevice(tester, tablet, landscape: true);
  await openTypedAiPage(tester, address: typedAddress, token: typedToken);
  await rotateDevice(tester, landscape: false);
  expect(unsavedQuestion, findsNothing);
  expectTyped(tester, address: typedAddress, token: typedToken);
  await rotateDevice(tester, landscape: true);
}
