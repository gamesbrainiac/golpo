import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_bar.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the line goes away and does not come back for this chapter while the player stays open
Future<void>
theLineGoesAwayAndDoesNotComeBackForThisChapterWhileThePlayerStaysOpen(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  expect(find.byKey(chapterSuggestionKey), findsNothing);
  // Cover and back, and later in the same chapter: heard again, not offered.
  tab.follow.shownNotifier.value = false;
  await tab.settle(tester);
  tab.follow
    ..seekTo(listeningPositionMs + 2 * 60 * 1000)
    ..setPlaying(true);
  tab.follow.shownNotifier.value = true;
  await tab.settle(tester);
  tab.follow.seekTo(listeningPositionMs + 4 * 60 * 1000);
  await tab.pause(tester);
  expect(tab.recogniser.requests, hasLength(3));
  expect(find.byKey(chapterSuggestionKey), findsNothing);
  expect(tab.review.calls, isEmpty);
}
