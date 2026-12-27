import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/listening_controller.dart';
import 'package:golpo/features/settings/listening_text.dart';

import '../support/listening_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: it cannot be turned on and the text says that this device or system version cannot do it
Future<void>
itCannotBeTurnedOnAndTheTextSaysThatThisDeviceOrSystemVersionCannotDoIt(
  WidgetTester tester,
) async {
  expect(listeningStatusText(tester), listeningDeviceUnsupported);
  expect(listeningStatusText(tester), contains('device or system version'));
  await tapListeningSwitch(tester);
  expect(listeningSwitchIsOn(tester), isFalse);
  expect(appContainer(tester).read(listeningEnabledProvider), isFalse);
  expect(testRecogniser.prepared, isEmpty);
}
