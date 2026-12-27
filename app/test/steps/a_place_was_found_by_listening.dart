import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: a place was found by listening
Future<void> aPlaceWasFoundByListening(WidgetTester tester) async {
  final tab = await openListeningTab(tester);
  await tab.pause(tester);
  expect(tab.markerAt, isNot(tab.follow.markedBlock));
}
