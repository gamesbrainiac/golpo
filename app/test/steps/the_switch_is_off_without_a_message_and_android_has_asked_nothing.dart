import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/listening_section.dart';

import '../support/listening_harness.dart';

/// Usage: the switch is off without a message, and Android has asked nothing
Future<void> theSwitchIsOffWithoutAMessageAndAndroidHasAskedNothing(
  WidgetTester tester,
) async {
  expect(listeningSwitchIsOn(tester), isFalse);
  expect(find.byKey(listeningStatusKey), findsNothing);
  expect(find.byKey(listeningExplanationYesKey), findsNothing);
  expect(testRecogniser.prepared, isEmpty);
}
