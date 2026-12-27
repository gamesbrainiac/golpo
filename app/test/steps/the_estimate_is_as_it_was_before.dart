import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the estimate is as it was before
Future<void> theEstimateIsAsItWasBefore(WidgetTester tester) async {
  final tab = listeningTab;
  expect(tab.markerAt, tab.follow.markedBlock);
  expect(await tab.heard(tester, 1), isEmpty);
}
