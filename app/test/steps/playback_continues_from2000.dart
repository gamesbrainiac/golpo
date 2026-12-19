import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/bookmark_sheet.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/bookmark_harness.dart';
import '../support/player_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: playback continues from 20:00
///
/// The book was playing, so it still is, from 20:00. The sheet is closed.
/// The jump was a long seek, so it left an automatic bookmark at the 1:00
/// the listener came from, next to the manual one at 20:00.
Future<void> playbackContinuesFrom2000(WidgetTester tester) async {
  expect(appEngine(tester).state.position, const Duration(minutes: 20));
  expect(testPlayer.backend.status.isSounding, isTrue);
  expect(find.byKey(bookmarkListKey), findsNothing);
  final stored = await storedBookmarks(tester);
  expect(
    [for (final b in stored) (b.kind, b.positionMs)],
    [(BookmarkKind.automatic, 60000), (BookmarkKind.manual, 20 * 60000)],
  );
}
