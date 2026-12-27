import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: {'Find my place'} says that this device does not recognise that language, and no recognition runs
Future<void> saysThatThisDeviceDoesNotRecogniseThatLanguageAndNoRecognitionRuns(
  WidgetTester tester,
  String param1,
) async {
  const reason = 'This device does not recognise the language of this text.';
  final tab = listeningTab;
  expect(tab.ear(tester).value, reason);
  expect(tab.ear(tester).onListen, isNull);
  await tab.tapText(tester, param1);
  expect(tab.message(tester), reason);
  expect(tab.recogniser.requests, isEmpty);
}
