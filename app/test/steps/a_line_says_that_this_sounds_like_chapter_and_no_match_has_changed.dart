import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: a line says that this sounds like chapter {7}, and no match has changed
Future<void> aLineSaysThatThisSoundsLikeChapterAndNoMatchHasChanged(
  WidgetTester tester,
  num param1,
) async {
  final tab = listeningTab;
  expect(
    find.textContaining('This sounds like chapter $param1'),
    findsOneWidget,
  );
  expect(tab.review.calls, isEmpty);
  expect(await tab.heard(tester, tab.follow.audioChapter!), isEmpty);
  tab.expectNothingMoved(tester);
}
