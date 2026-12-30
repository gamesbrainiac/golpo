import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/recap/recap_tab.dart';

import '../support/recap_harness.dart';

/// Usage: it names the model, the chapter it reaches and that it can be wrong
Future<void> itNamesTheModelTheChapterItReachesAndThatItCanBeWrong(
  WidgetTester tester,
) async {
  final label = allOf(
    contains('Written by an AI (gemma4:12b)'),
    contains('can be wrong'),
    contains(recapChapterTitles[2]),
  );
  expect(
    recapWords(tester, recapLabelKey),
    label,
    reason: 'on its first lines',
  );
  await tapRecap(tester, recapReadAllKey);
  expect(find.byKey(recapTextKey), findsOneWidget);
  expect(recapWords(tester, recapLabelKey), label, reason: 'and on all of it');
}
