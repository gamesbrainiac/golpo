import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_bar.dart';
import 'package:golpo/features/settings/listening_text.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the question about it stays until the listener answers it
Future<void> theQuestionAboutItStaysUntilTheListenerAnswersIt(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  final question = listeningDownloadQuestion('English');
  expect(tab.message(tester), question);
  // Later, elsewhere in the book, and after a look at the cover.
  await tab.letMessageGo(tester);
  tab.follow.seekTo(listeningPositionMs + 2 * 60 * 1000);
  await tab.settle(tester);
  tab.follow.shownNotifier.value = false;
  await tab.settle(tester);
  tab.follow.shownNotifier.value = true;
  await tab.settle(tester);
  expect(tab.message(tester), question);
  await tab.tap(tester, languageDataNoKey);
  expect(find.byKey(listeningQuestionKey), findsNothing);
}
