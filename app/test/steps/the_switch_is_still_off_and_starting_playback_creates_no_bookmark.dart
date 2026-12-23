import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/playback_settings_screen.dart';

import '../support/bookmark_harness.dart';
import '../support/player_harness.dart';
import '../support/player_ui_harness.dart';
import '../support/shell_harness.dart';

/// Usage: the switch is still off and starting playback creates no bookmark
///
/// Reads the switch on the restarted app's settings screen, then taps the
/// scenario's book (which starts playback) and checks it has no bookmark.
Future<void> theSwitchIsStillOffAndStartingPlaybackCreatesNoBookmark(
  WidgetTester tester,
) async {
  await openPlaybackSettings(tester);
  await tester.ensureVisible(find.byKey(bookmarkOnPlaySwitchKey));
  await tester.pumpAndSettle();
  expect(
    spokenText(nodeOf(tester, bookmarkOnPlaySwitchKey)),
    endsWith(', off'),
  );
  expect(spokenText(nodeOf(tester, bookmarkOnSkipSwitchKey)), endsWith(', on'));
  await tester.pageBack();
  await tester.pumpAndSettle();
  await tester.tap(navDestination('Library'));
  await tester.pumpAndSettle();
  await ensureBookLoaded(tester);
  expect(testPlayer.backend.status.isSounding, isTrue);
  expect(await storedBookmarks(tester), isEmpty);
}
