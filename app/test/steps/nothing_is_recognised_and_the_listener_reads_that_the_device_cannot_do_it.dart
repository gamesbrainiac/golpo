import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: nothing is recognised and the listener reads that the device cannot do it
Future<void> nothingIsRecognisedAndTheListenerReadsThatTheDeviceCannotDoIt(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  expect(tab.recogniser.requests, isEmpty);
  expect(
    tab.message(tester),
    'This device or system version cannot recognise speech by itself.',
  );
}
