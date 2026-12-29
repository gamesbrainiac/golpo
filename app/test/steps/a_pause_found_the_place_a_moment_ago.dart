import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';
import '../support/reader_highlight_checks.dart';

/// Usage: a pause found the place a moment ago
Future<void> aPauseFoundThePlaceAMomentAgo(WidgetTester tester) async {
  final tab = await openListeningTab(tester, sentences: true);
  await tab.pause(tester);
  await tab.let(tester, const Duration(seconds: 4));
  expect(tab.recogniser.requests, hasLength(1));
  expect(markedText(tester), isNull);
}
