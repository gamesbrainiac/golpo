import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/recap/recap_tab.dart';

import '../support/recap_harness.dart';

/// Usage: a new one is made only when the user asks for it
Future<void> aNewOneIsMadeOnlyWhenTheUserAsksForIt(WidgetTester tester) async {
  final before = recapWorld.asked.length;
  await tapRecap(tester, recapReadAllKey);
  expect(recapWorld.asked, hasLength(before));
  await tapRecap(tester, recapUpdateKey);
  expect(recapWorld.asked.length, greaterThan(before));
  expect(
    recapWords(tester, recapLabelKey),
    allOf(contains(recapChapterTitles[4]), isNot(contains('since then'))),
  );
}
