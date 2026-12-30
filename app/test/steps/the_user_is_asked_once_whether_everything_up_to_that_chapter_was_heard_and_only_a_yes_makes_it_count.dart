import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/recap/recap_tab.dart';
import 'package:golpo/features/player/recap/recap_text.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';

import '../support/library_harness.dart';
import '../support/recap_harness.dart';

/// Usage: the user is asked once whether everything up to that chapter was heard, and only a yes makes it count
Future<void>
theUserIsAskedOnceWhetherEverythingUpToThatChapterWasHeardAndOnlyAYesMakesItCount(
  WidgetTester tester,
) async {
  final question = find.text(recapHeardQuestion(recapChapterTitles[3]));
  final progress = testLibrary.progress;
  final bookId = recapWorld.bookId;
  expect(question, findsOneWidget);
  expect(find.byKey(recapListKey), findsNothing);
  expect(await progress.playedSpans(bookId), isEmpty);

  // A no: nothing counts, and the question does not come back.
  await tapRecap(tester, recapHeardNoKey);
  expect(question, findsNothing);
  expect(recapWords(tester, recapMessageKey), contains('nothing to sum up'));
  await tapRecap(tester, playerTabCoverKey);
  await openRecapTab(tester);
  expect(question, findsNothing);
  expect(await progress.playedSpans(bookId), isEmpty);

  // Only "Reset progress" lets it come again; then a yes counts.
  final position = (await progress.getProgress(bookId))!.positionMs;
  await progress.resetProgress(bookId);
  await progress.setPosition(bookId, position);
  await progress.flush();
  await tapRecap(tester, playerTabCoverKey);
  await openRecapTab(tester);
  expect(question, findsOneWidget);
  await tapRecap(tester, recapHeardYesKey);
  expect(question, findsNothing);
  expect(find.byKey(recapListKey), findsOneWidget);
  expect(find.byKey(recapChapterKey(3)), findsOneWidget);
  expect(recapWorld.asked, isEmpty);
}
