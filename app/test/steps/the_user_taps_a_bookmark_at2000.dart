import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/bookmark_harness.dart';
import '../support/player_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: the user taps a bookmark at 20:00
///
/// The book has only that manual bookmark. A minute of audio has played, so
/// the jump is a long seek from 1:00, which adds an automatic bookmark there
/// (PLY-503; the next step checks it).
Future<void> theUserTapsABookmarkAt2000(WidgetTester tester) async {
  final service = await loadBookWithoutBookmarks(tester);
  final bookmark = await addBookmark(
    tester,
    service,
    const Duration(minutes: 20),
    note: 'Chapter notes',
  );
  testPlayer.clock.advance(const Duration(seconds: 60));
  await settlePlayer(tester);
  expect(appEngine(tester).state.position, const Duration(minutes: 1));
  await openBookmarkSheet(tester);
  await tapBookmarkRow(tester, bookmark);
}
